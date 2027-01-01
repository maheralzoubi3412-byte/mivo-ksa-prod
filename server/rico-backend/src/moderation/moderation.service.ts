import { BadRequestException, Injectable, Logger, NotFoundException } from '@nestjs/common';
import { InjectModel } from '@nestjs/mongoose';
import { Model, Types } from 'mongoose';
import { ContentReport, ContentReportDocument } from './schemas/report.schema';
import { CustomerBlock, CustomerBlockDocument } from './schemas/block.schema';
import { Customer, CustomerDocument } from '../customers/schemas/customer.schema';
import { CustomerRequest, CustomerRequestDocument } from '../requests/schemas/request.schema';
import { CreateReportDto } from './dto/create-report.dto';
import {
  AUTO_HIDE_REPORTER_THRESHOLD,
  MAX_REPORTS_PER_TARGET_PER_DAY,
  REPORT_REASON_LABELS,
  REPORT_SLA_HOURS,
  ReportTarget,
} from './moderation.constants';
import { MailerService } from '../mailer/mailer.service';
import { brandFor } from '../common/constants/brands';

const DAY_MS = 24 * 60 * 60 * 1000;

export interface ReportOutcome {
  id: string;
  status: 'received';
  /** True when this report pushed the card over the auto-hide threshold. */
  hidden: boolean;
}

// The runtime half of App Store guideline 1.2: a way to report content, a
// way to block a person, and a switch that takes a card down while humans
// catch up. The write-time half — refusing abusive text before it is ever
// published — lives in ./profanity.ts.
@Injectable()
export class ModerationService {
  private readonly logger = new Logger(ModerationService.name);

  constructor(
    @InjectModel(ContentReport.name) private readonly reportModel: Model<ContentReportDocument>,
    @InjectModel(CustomerBlock.name) private readonly blockModel: Model<CustomerBlockDocument>,
    @InjectModel(Customer.name) private readonly customerModel: Model<CustomerDocument>,
    @InjectModel(CustomerRequest.name) private readonly requestModel: Model<CustomerRequestDocument>,
    private readonly mailerService: MailerService,
  ) {}

  async report(
    dto: CreateReportDto,
    reporter: CustomerDocument | null,
    context: { baseUrl: string; brand?: string },
  ): Promise<ReportOutcome> {
    const reporterId = reporter ? (reporter._id as Types.ObjectId) : null;

    if (dto.targetType === 'professional' && reporterId && String(reporterId) === dto.targetId) {
      throw new BadRequestException({ error: 'cannot_report_self' });
    }

    // Signed-in reporters are capped per target per day. A signed-out one
    // can't be counted this way; the IP rate limiter on the route is what
    // holds there.
    if (reporterId) {
      const since = new Date(Date.now() - DAY_MS);
      const recent = await this.reportModel.countDocuments({
        reporterId,
        targetType: dto.targetType,
        targetId: dto.targetId,
        createdAt: { $gte: since },
      });
      if (recent >= MAX_REPORTS_PER_TARGET_PER_DAY) {
        throw new BadRequestException({ error: 'report_already_filed' });
      }
    }

    const snapshot = await this.snapshotOf(dto.targetType, dto.targetId);

    const report = await this.reportModel.create({
      reporterId,
      targetType: dto.targetType,
      targetId: dto.targetId,
      reason: dto.reason,
      note: dto.note?.trim() || null,
      snapshot,
      status: 'new',
    });

    const hidden = await this.maybeAutoHide(dto.targetType, dto.targetId);

    // Best effort, like every other notification in this codebase: a report
    // that is saved has done its job even if the mail server is down.
    void this.notifyOwner(report, snapshot, reporter, context).catch((e) =>
      this.logger.warn(`report email failed: ${e instanceof Error ? e.message : e}`),
    );

    return { id: String(report._id), status: 'received', hidden };
  }

  /** The ids this person never wants to see — fed into professional search. */
  async blockedIdsFor(customerId: Types.ObjectId | null | undefined): Promise<Types.ObjectId[]> {
    if (!customerId) return [];
    const rows = await this.blockModel.find({ customerId }).select('blockedId').lean();
    return rows.map((r) => r.blockedId);
  }

  /**
   * Everyone this person should not see in a result list: the people they
   * blocked, and the people who blocked them.
   *
   * Both directions, because a block only works if it is mutual in effect —
   * hiding the blocker from the blocked person's search is what stops the
   * blocked person from simply requesting them again from the card.
   */
  async invisibleIdsFor(customerId: Types.ObjectId | null | undefined): Promise<Types.ObjectId[]> {
    if (!customerId) return [];
    const rows = await this.blockModel
      .find({ $or: [{ customerId }, { blockedId: customerId }] })
      .select('customerId blockedId')
      .lean();

    const ids = new Map<string, Types.ObjectId>();
    for (const row of rows) {
      const other = String(row.customerId) === String(customerId) ? row.blockedId : row.customerId;
      ids.set(String(other), other);
    }
    return [...ids.values()];
  }

  async listBlocks(customer: CustomerDocument) {
    const rows = await this.blockModel
      .find({ customerId: customer._id })
      .sort({ createdAt: -1 })
      .lean();

    const ids = rows.map((r) => r.blockedId);
    const people = await this.customerModel
      .find({ _id: { $in: ids } })
      .select('name professional.profession')
      .lean();
    const byId = new Map(people.map((p) => [String(p._id), p]));

    return {
      blocked: rows.map((row) => {
        const person = byId.get(String(row.blockedId));
        return {
          customerId: String(row.blockedId),
          // A blocked account that has since been deleted still shows, so the
          // list never silently loses a row the person put there.
          name: person?.name ?? 'حساب محذوف',
          profession: person?.professional?.profession ?? null,
          blockedAt: (row as { createdAt?: Date }).createdAt ?? null,
        };
      }),
    };
  }

  async block(customer: CustomerDocument, targetId: string) {
    if (String(customer._id) === targetId) {
      throw new BadRequestException({ error: 'cannot_block_self' });
    }
    const exists = await this.customerModel.exists({ _id: targetId });
    if (!exists) throw new NotFoundException({ error: 'customer_not_found' });

    // Upsert, not create: blocking someone already blocked is a no-op the
    // app shouldn't have to special-case.
    await this.blockModel.updateOne(
      { customerId: customer._id, blockedId: new Types.ObjectId(targetId) },
      { $setOnInsert: { customerId: customer._id, blockedId: new Types.ObjectId(targetId) } },
      { upsert: true },
    );
    return { ok: true, blocked: true };
  }

  async unblock(customer: CustomerDocument, targetId: string) {
    await this.blockModel.deleteOne({ customerId: customer._id, blockedId: targetId });
    return { ok: true, blocked: false };
  }

  /** Does either side block the other? Checked before a lead is delivered. */
  async eitherBlocks(a: Types.ObjectId, b: Types.ObjectId): Promise<boolean> {
    const found = await this.blockModel.exists({
      $or: [
        { customerId: a, blockedId: b },
        { customerId: b, blockedId: a },
      ],
    });
    return Boolean(found);
  }

  // ---- Owner dashboard ----------------------------------------------------

  /** The queue: what is waiting, oldest first — the 24-hour clock's order. */
  async listReports(status: string | undefined, page = 1, limit = 30) {
    const filter = status && status !== 'all' ? { status } : {};
    const [rows, total] = await Promise.all([
      this.reportModel
        .find(filter)
        .sort({ status: 1, createdAt: 1 })
        .skip((page - 1) * limit)
        .limit(limit)
        .lean(),
      this.reportModel.countDocuments(filter),
    ]);

    const reporterIds = rows.map((r) => r.reporterId).filter(Boolean) as Types.ObjectId[];
    const reporters = await this.customerModel
      .find({ _id: { $in: reporterIds } })
      .select('name email')
      .lean();
    const byId = new Map(reporters.map((r) => [String(r._id), r]));

    return {
      total,
      page,
      reports: rows.map((row) => ({
        id: String(row._id),
        targetType: row.targetType,
        targetId: row.targetId,
        reason: row.reason,
        reasonLabel: REPORT_REASON_LABELS[row.reason],
        note: row.note,
        snapshot: row.snapshot,
        status: row.status,
        resolution: row.resolution,
        createdAt: (row as { createdAt?: Date }).createdAt ?? null,
        reviewedAt: row.reviewedAt,
        reporter: row.reporterId
          ? {
              id: String(row.reporterId),
              name: byId.get(String(row.reporterId))?.name ?? 'حساب محذوف',
              email: byId.get(String(row.reporterId))?.email ?? null,
            }
          : null,
      })),
    };
  }

  /** How many are still waiting, and how many have blown the 24-hour window. */
  async reportsSummary() {
    const overdueBefore = new Date(Date.now() - REPORT_SLA_HOURS * 60 * 60 * 1000);
    const [open, overdue] = await Promise.all([
      this.reportModel.countDocuments({ status: 'new' }),
      this.reportModel.countDocuments({ status: 'new', createdAt: { $lt: overdueBefore } }),
    ]);
    return { open, overdue, slaHours: REPORT_SLA_HOURS };
  }

  /**
   * Closes a report.
   *
   * 'actioned' keeps a reported card hidden and switches the professional
   * off, 'dismissed' puts it back in search — which is the only way a card
   * auto-hidden by [maybeAutoHide] returns. Both are deliberate human acts:
   * nothing here expires on a timer.
   */
  async resolveReport(
    id: string,
    decision: 'actioned' | 'dismissed',
    resolution: string | null,
    accountId: Types.ObjectId,
  ) {
    const report = await this.reportModel.findById(id);
    if (!report) throw new NotFoundException({ error: 'report_not_found' });

    report.status = decision;
    report.resolution = resolution?.trim() || null;
    report.reviewedBy = accountId;
    report.reviewedAt = new Date();
    await report.save();

    if (report.targetType === 'professional' && Types.ObjectId.isValid(report.targetId)) {
      if (decision === 'actioned') {
        await this.customerModel.updateOne(
          { _id: report.targetId },
          { $set: { 'professional.hiddenAt': new Date(), 'professional.isAvailable': false } },
        );
      } else {
        // Only lift the hide when nothing else is still open against the same
        // card — two reports, one dismissed, must not clear the other.
        const stillOpen = await this.reportModel.countDocuments({
          targetType: 'professional',
          targetId: report.targetId,
          status: { $in: ['new', 'reviewed'] },
        });
        if (stillOpen === 0) {
          await this.customerModel.updateOne(
            { _id: report.targetId },
            { $set: { 'professional.hiddenAt': null } },
          );
        }
      }
    }

    if (report.targetType === 'review' && decision === 'actioned' && Types.ObjectId.isValid(report.targetId)) {
      // The order and its stars stay — only the words come down.
      await this.requestModel.updateOne({ _id: report.targetId }, { $set: { 'rating.comment': null } });
    }

    return { ok: true, status: report.status };
  }

  // Takes a card out of search once enough different people have reported it,
  // and leaves it out until a human clears it from the owner dashboard. The
  // account itself stays usable — its owner can still search and order, they
  // are simply not advertised while the complaint is open.
  private async maybeAutoHide(targetType: ReportTarget, targetId: string): Promise<boolean> {
    if (targetType !== 'professional') return false;
    if (!Types.ObjectId.isValid(targetId)) return false;

    const reporters = await this.reportModel.distinct('reporterId', {
      targetType: 'professional',
      targetId,
      status: { $in: ['new', 'reviewed'] },
    });
    // distinct() returns one null for every signed-out reporter collapsed
    // together, which is the conservative count — they could be one person.
    if (reporters.length < AUTO_HIDE_REPORTER_THRESHOLD) return false;

    const result = await this.customerModel.updateOne(
      { _id: targetId, 'professional.hiddenAt': null },
      { $set: { 'professional.hiddenAt': new Date() } },
    );
    if (result.modifiedCount > 0) {
      this.logger.warn(`professional ${targetId} hidden after ${reporters.length} reports`);
      return true;
    }
    return false;
  }

  private async snapshotOf(targetType: ReportTarget, targetId: string): Promise<string | null> {
    try {
      if (targetType === 'professional') {
        if (!Types.ObjectId.isValid(targetId)) return null;
        const person = await this.customerModel.findById(targetId).select('name professional').lean();
        if (!person) return null;
        const p = person.professional;
        return [person.name, p?.profession, p?.headline, p?.bio, (p?.skills ?? []).join('، ')]
          .filter(Boolean)
          .join('\n');
      }
      if (targetType === 'review') {
        if (!Types.ObjectId.isValid(targetId)) return null;
        const order = await this.requestModel.findById(targetId).select('rating customerName').lean();
        if (!order?.rating) return null;
        return `${order.rating.stars}★ — ${order.rating.comment ?? ''}`.trim();
      }
      return null;
    } catch {
      // A snapshot is context, not the report. Never let it stop one.
      return null;
    }
  }

  private async notifyOwner(
    report: ContentReportDocument,
    snapshot: string | null,
    reporter: CustomerDocument | null,
    context: { baseUrl: string; brand?: string },
  ): Promise<void> {
    const to = process.env.MODERATION_EMAIL?.trim() || process.env.OWNER_EMAIL?.trim();
    if (!to) {
      this.logger.warn('no MODERATION_EMAIL/OWNER_EMAIL set — report saved without an email');
      return;
    }

    await this.mailerService.sendContentReportEmail({
      to,
      reportId: String(report._id),
      targetLabel: `${report.targetType} — ${report.targetId}`,
      reasonLabel: REPORT_REASON_LABELS[report.reason],
      note: report.note,
      snapshot,
      reporterLabel: reporter ? `${reporter.name} (${reporter.email})` : 'مستخدم غير مسجّل',
      dashboardUrl: `${context.baseUrl}/owner/dashboard?tab=reports`,
      brandName: brandFor(context.brand).name,
    });
  }
}

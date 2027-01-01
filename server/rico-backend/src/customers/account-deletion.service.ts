import { Injectable, Logger } from '@nestjs/common';
import { InjectModel } from '@nestjs/mongoose';
import { Model, Types } from 'mongoose';
import { Customer, CustomerDocument } from './schemas/customer.schema';
import { CustomerOtp, CustomerOtpDocument } from './schemas/customer-otp.schema';
import { CustomerToken, CustomerTokenDocument } from './schemas/customer-token.schema';
import { ProfessionalFile, ProfessionalFileDocument } from '../professionals/schemas/professional-file.schema';
import {
  ProfessionalRequest,
  ProfessionalRequestDocument,
} from '../professionals/schemas/professional-request.schema';
import { CustomerRequest, CustomerRequestDocument } from '../requests/schemas/request.schema';
import { CustomerBlock, CustomerBlockDocument } from '../moderation/schemas/block.schema';
import { ContentReport, ContentReportDocument } from '../moderation/schemas/report.schema';

/** What a deleted person's name becomes on the records that outlive them. */
export const DELETED_CUSTOMER_NAME = 'حساب محذوف';

export interface DeletionSummary {
  ok: true;
  /** Orders left with the shops, with the person scrubbed off them. */
  ordersAnonymized: number;
  /** In-flight orders cancelled, because nobody is coming to collect them. */
  ordersCancelled: number;
  /** Leads deleted outright — they are nothing but someone's name and phone. */
  leadsDeleted: number;
  filesDeleted: number;
}

// App Store guideline 5.1.1(v): an account made in the app has to be
// deletable in the app. Not a support email, not a web form — a button.
//
// Deletion here means the person is gone: the account, both ends of their
// business card, every lead with their phone number on it, every session and
// every code. What stays is what belongs to someone else — the orders shops
// prepared — and those keep only what an order needs to exist (what was
// bought, for how much, when), with the person scrubbed off.
//
// Deliberately immediate, with no grace period and no "deactivated" state.
// A deletion that a later login silently undoes is not a deletion, and it is
// the first thing an App Review tester checks.
@Injectable()
export class AccountDeletionService {
  private readonly logger = new Logger(AccountDeletionService.name);

  constructor(
    @InjectModel(Customer.name) private readonly customerModel: Model<CustomerDocument>,
    @InjectModel(CustomerOtp.name) private readonly otpModel: Model<CustomerOtpDocument>,
    @InjectModel(CustomerToken.name) private readonly tokenModel: Model<CustomerTokenDocument>,
    @InjectModel(ProfessionalFile.name) private readonly fileModel: Model<ProfessionalFileDocument>,
    @InjectModel(ProfessionalRequest.name)
    private readonly leadModel: Model<ProfessionalRequestDocument>,
    @InjectModel(CustomerRequest.name) private readonly orderModel: Model<CustomerRequestDocument>,
    @InjectModel(CustomerBlock.name) private readonly blockModel: Model<CustomerBlockDocument>,
    @InjectModel(ContentReport.name) private readonly reportModel: Model<ContentReportDocument>,
  ) {}

  async deleteAccount(customer: CustomerDocument): Promise<DeletionSummary> {
    const customerId = customer._id as Types.ObjectId;

    // 1. In-flight orders first. A shop that is mid-way through preparing an
    //    order has to be told nobody is coming — leaving it 'new' would have
    //    it chased by the unanswered-order sweep forever.
    const cancelled = await this.orderModel.updateMany(
      { customerId, stage: { $in: ['new', 'confirmed', 'ready'] } },
      {
        $set: {
          stage: 'cancelled',
          status: 'handled',
          stageUpdatedAt: new Date(),
          cancelledBy: 'customer',
          vendorNote: 'العميل حذف حسابه',
        },
      },
    );

    // 2. The words they left on a shop, before the orders they belong to are
    //    detached. Its own statement, and scoped to orders that actually
    //    carry a rating: `rating` is null on most of them, and Mongo refuses
    //    to set a field inside a null rather than quietly skipping the row.
    await this.orderModel.updateMany(
      { customerId, 'rating.stars': { $exists: true } },
      { $set: { 'rating.comment': null } },
    );

    // 3. Then scrub the person off every order, finished or cancelled. The
    //    order stays: it is the shop's own record of a sale it made, and the
    //    totals behind their dashboard. What it no longer carries is who
    //    bought it — no id, no name, no phone.
    const anonymized = await this.orderModel.updateMany(
      { customerId },
      {
        $set: {
          customerId: null,
          customerName: DELETED_CUSTOMER_NAME,
          customerPhone: '',
          customerNote: null,
        },
      },
    );

    // 4. Leads are deleted rather than scrubbed, in both directions: a lead
    //    with the name and phone taken out is an empty row, and the
    //    professional it was sent to has no claim on a stranger's details.
    const leads = await this.leadModel.deleteMany({
      $or: [{ customerId }, { professionalId: customerId }],
    });

    // 5. The CV and the photo — the two files that carry a face and, often,
    //    an address and an ID number.
    const files = await this.fileModel.deleteMany({ customerId });

    // 6. Blocks in both directions. The people who blocked them lose nothing:
    //    the account they were avoiding no longer exists.
    await this.blockModel.deleteMany({ $or: [{ customerId }, { blockedId: customerId }] });

    // 7. Reports they filed stay — they are moderation history about someone
    //    else's content, and deleting them would let a reported professional
    //    clear their own file by deleting a complainant's account. The
    //    reporter is detached instead, so nothing points back at a person.
    await this.reportModel.updateMany({ reporterId: customerId }, { $set: { reporterId: null } });

    // 8. Every session and every unused code, so no token outlives the
    //    account it authenticated.
    await Promise.all([
      this.tokenModel.deleteMany({ customerId }),
      this.otpModel.deleteMany({ customerId }),
    ]);

    // 9. The account itself, last: if anything above throws, the account is
    //    still there and the call can be retried. The reverse order would
    //    leave orphans nobody could find again.
    await this.customerModel.deleteOne({ _id: customerId });

    this.logger.log(
      `account ${customerId} deleted: ${anonymized.modifiedCount} orders anonymized, ` +
        `${cancelled.modifiedCount} cancelled, ${leads.deletedCount} leads and ${files.deletedCount} files removed`,
    );

    return {
      ok: true,
      ordersAnonymized: anonymized.modifiedCount ?? 0,
      ordersCancelled: cancelled.modifiedCount ?? 0,
      leadsDeleted: leads.deletedCount ?? 0,
      filesDeleted: files.deletedCount ?? 0,
    };
  }
}

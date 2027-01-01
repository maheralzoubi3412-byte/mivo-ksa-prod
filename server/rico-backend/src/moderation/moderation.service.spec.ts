import mongoose, { Model, Types } from 'mongoose';
import { MongoMemoryServer } from 'mongodb-memory-server';
import { BadRequestException } from '@nestjs/common';
import { ModerationService } from './moderation.service';
import { ContentReport, ContentReportDocument, ContentReportSchema } from './schemas/report.schema';
import { CustomerBlock, CustomerBlockDocument, CustomerBlockSchema } from './schemas/block.schema';
import { Customer, CustomerDocument, CustomerSchema } from '../customers/schemas/customer.schema';
import {
  CustomerRequest,
  CustomerRequestDocument,
  CustomerRequestSchema,
} from '../requests/schemas/request.schema';
import { MailerService } from '../mailer/mailer.service';
import { AUTO_HIDE_REPORTER_THRESHOLD, MAX_REPORTS_PER_TARGET_PER_DAY } from './moderation.constants';

describe('ModerationService', () => {
  let mongod: MongoMemoryServer;
  let service: ModerationService;
  let reportModel: Model<ContentReportDocument>;
  let blockModel: Model<CustomerBlockDocument>;
  let customerModel: Model<CustomerDocument>;
  let requestModel: Model<CustomerRequestDocument>;
  let sentReports: { to: string; targetLabel: string }[];

  const CONTEXT = { baseUrl: 'https://example.test', brand: 'rico' };

  beforeAll(async () => {
    mongod = await MongoMemoryServer.create();
    await mongoose.connect(mongod.getUri());

    reportModel = mongoose.model(ContentReport.name, ContentReportSchema) as unknown as Model<ContentReportDocument>;
    blockModel = mongoose.model(CustomerBlock.name, CustomerBlockSchema) as unknown as Model<CustomerBlockDocument>;
    customerModel = mongoose.model(Customer.name, CustomerSchema) as unknown as Model<CustomerDocument>;
    requestModel = mongoose.model(CustomerRequest.name, CustomerRequestSchema) as unknown as Model<CustomerRequestDocument>;
  }, 60_000);

  afterAll(async () => {
    await mongoose.disconnect();
    await mongod.stop();
  });

  beforeEach(async () => {
    await Promise.all([
      reportModel.deleteMany({}),
      blockModel.deleteMany({}),
      customerModel.deleteMany({}),
      requestModel.deleteMany({}),
    ]);
    sentReports = [];
    process.env.MODERATION_EMAIL = 'safety@example.test';
    const mailer = {
      sendContentReportEmail: jest.fn(async ({ to, targetLabel }) => {
        sentReports.push({ to, targetLabel });
      }),
    } as unknown as MailerService;
    service = new ModerationService(reportModel, blockModel, customerModel, requestModel, mailer);
  });

  let seq = 0;
  async function makeCustomer(name = 'شخص', withCard = true): Promise<CustomerDocument> {
    seq += 1;
    return customerModel.create({
      name,
      email: `person-${seq}@example.com`,
      passwordHash: 'x',
      phone: '+966550000000',
      emailVerified: true,
      professional: withCard
        ? {
            profession: 'painter',
            headline: 'دهانات داخلية',
            serviceLocation: { type: 'Point', coordinates: [35.9, 31.9] },
          }
        : null,
    });
  }

  describe('report', () => {
    it('records the complaint and who made it', async () => {
      const reporter = await makeCustomer('المُبلِّغ');
      const target = await makeCustomer('المُبلَّغ عنه');

      const outcome = await service.report(
        { targetType: 'professional', targetId: String(target._id), reason: 'offensive', note: 'كلام بذيء' },
        reporter,
        CONTEXT,
      );

      expect(outcome.status).toBe('received');
      const saved = await reportModel.findById(outcome.id).lean();
      expect(saved!.reporterId!.toString()).toBe(String(reporter._id));
      expect(saved!.status).toBe('new');
      expect(saved!.note).toBe('كلام بذيء');
    });

    // Without it, a card edited between the complaint and the review reads as
    // innocent and the queue is unusable.
    it('snapshots what the card said at the time', async () => {
      const target = await makeCustomer('أبو خالد');

      const outcome = await service.report(
        { targetType: 'professional', targetId: String(target._id), reason: 'fake' },
        null,
        CONTEXT,
      );

      const saved = await reportModel.findById(outcome.id).lean();
      expect(saved!.snapshot).toContain('أبو خالد');
      expect(saved!.snapshot).toContain('دهانات داخلية');
    });

    it('accepts a report from someone signed out', async () => {
      const target = await makeCustomer();

      const outcome = await service.report(
        { targetType: 'professional', targetId: String(target._id), reason: 'spam' },
        null,
        CONTEXT,
      );

      expect((await reportModel.findById(outcome.id).lean())!.reporterId).toBeNull();
    });

    it('emails whoever runs the platform', async () => {
      const target = await makeCustomer();

      await service.report(
        { targetType: 'professional', targetId: String(target._id), reason: 'illegal' },
        null,
        CONTEXT,
      );
      // The email is fire-and-forget, so let the microtask queue drain.
      await new Promise((resolve) => setImmediate(resolve));

      expect(sentReports).toHaveLength(1);
      expect(sentReports[0].to).toBe('safety@example.test');
    });

    it('refuses a fourth report of the same card by the same person', async () => {
      const reporter = await makeCustomer('المُبلِّغ');
      const target = await makeCustomer();
      const dto = { targetType: 'professional' as const, targetId: String(target._id), reason: 'spam' as const };

      for (let i = 0; i < MAX_REPORTS_PER_TARGET_PER_DAY; i += 1) {
        await service.report(dto, reporter, CONTEXT);
      }

      await expect(service.report(dto, reporter, CONTEXT)).rejects.toBeInstanceOf(BadRequestException);
    });

    it('refuses a report of yourself', async () => {
      const person = await makeCustomer();

      await expect(
        service.report(
          { targetType: 'professional', targetId: String(person._id), reason: 'other' },
          person,
          CONTEXT,
        ),
      ).rejects.toBeInstanceOf(BadRequestException);
    });
  });

  describe('auto-hide', () => {
    it('takes a card out of search once enough different people report it', async () => {
      const target = await makeCustomer();
      let outcome!: Awaited<ReturnType<ModerationService['report']>>;

      for (let i = 0; i < AUTO_HIDE_REPORTER_THRESHOLD; i += 1) {
        const reporter = await makeCustomer(`مُبلِّغ ${i}`, false);
        outcome = await service.report(
          { targetType: 'professional', targetId: String(target._id), reason: 'offensive' },
          reporter,
          CONTEXT,
        );
      }

      expect(outcome.hidden).toBe(true);
      const after = await customerModel.findById(target._id).lean();
      expect(after!.professional!.hiddenAt).toBeInstanceOf(Date);
    });

    it('leaves a card up below the threshold', async () => {
      const target = await makeCustomer();
      const reporter = await makeCustomer('واحد', false);

      const outcome = await service.report(
        { targetType: 'professional', targetId: String(target._id), reason: 'offensive' },
        reporter,
        CONTEXT,
      );

      expect(outcome.hidden).toBe(false);
      expect((await customerModel.findById(target._id).lean())!.professional!.hiddenAt).toBeNull();
    });

    // Three taps from one angry customer is one opinion, and the daily cap
    // already limits it — this is the belt to that's braces.
    it('counts reporters, not reports', async () => {
      const target = await makeCustomer();
      const reporter = await makeCustomer('نفس الشخص', false);
      const dto = { targetType: 'professional' as const, targetId: String(target._id), reason: 'spam' as const };

      for (let i = 0; i < MAX_REPORTS_PER_TARGET_PER_DAY; i += 1) {
        await service.report(dto, reporter, CONTEXT);
      }

      expect((await customerModel.findById(target._id).lean())!.professional!.hiddenAt).toBeNull();
    });
  });

  describe('resolving', () => {
    it('puts a dismissed card back in search', async () => {
      const target = await makeCustomer();
      const outcome = await service.report(
        { targetType: 'professional', targetId: String(target._id), reason: 'spam' },
        null,
        CONTEXT,
      );
      await customerModel.updateOne({ _id: target._id }, { $set: { 'professional.hiddenAt': new Date() } });

      await service.resolveReport(outcome.id, 'dismissed', 'ما في مخالفة', new Types.ObjectId());

      expect((await customerModel.findById(target._id).lean())!.professional!.hiddenAt).toBeNull();
    });

    it('keeps a card down while another complaint is still open', async () => {
      const target = await makeCustomer();
      const first = await service.report(
        { targetType: 'professional', targetId: String(target._id), reason: 'spam' },
        await makeCustomer('أول', false),
        CONTEXT,
      );
      await service.report(
        { targetType: 'professional', targetId: String(target._id), reason: 'fake' },
        await makeCustomer('ثاني', false),
        CONTEXT,
      );
      await customerModel.updateOne({ _id: target._id }, { $set: { 'professional.hiddenAt': new Date() } });

      await service.resolveReport(first.id, 'dismissed', null, new Types.ObjectId());

      expect((await customerModel.findById(target._id).lean())!.professional!.hiddenAt).toBeInstanceOf(Date);
    });

    it('an actioned card stays hidden and is switched off', async () => {
      const target = await makeCustomer();
      const outcome = await service.report(
        { targetType: 'professional', targetId: String(target._id), reason: 'illegal' },
        null,
        CONTEXT,
      );

      await service.resolveReport(outcome.id, 'actioned', 'مخالف', new Types.ObjectId());

      const after = await customerModel.findById(target._id).lean();
      expect(after!.professional!.hiddenAt).toBeInstanceOf(Date);
      expect(after!.professional!.isAvailable).toBe(false);
    });
  });

  describe('blocking', () => {
    it('hides both directions from search', async () => {
      const me = await makeCustomer('أنا');
      const them = await makeCustomer('هم');

      await service.block(me, String(them._id));

      expect((await service.invisibleIdsFor(me._id as Types.ObjectId)).map(String)).toEqual([String(them._id)]);
      // And the person I blocked no longer sees me either, so they can't
      // simply request me from the card instead.
      expect((await service.invisibleIdsFor(them._id as Types.ObjectId)).map(String)).toEqual([String(me._id)]);
    });

    it('blocking twice is the same block', async () => {
      const me = await makeCustomer('أنا');
      const them = await makeCustomer('هم');

      await service.block(me, String(them._id));
      await service.block(me, String(them._id));

      expect(await blockModel.countDocuments({})).toBe(1);
    });

    it('unblocking restores them', async () => {
      const me = await makeCustomer('أنا');
      const them = await makeCustomer('هم');
      await service.block(me, String(them._id));

      await service.unblock(me, String(them._id));

      expect(await service.invisibleIdsFor(me._id as Types.ObjectId)).toEqual([]);
      expect(await service.eitherBlocks(me._id as Types.ObjectId, them._id as Types.ObjectId)).toBe(false);
    });

    it('refuses to block yourself', async () => {
      const me = await makeCustomer();

      await expect(service.block(me, String(me._id))).rejects.toBeInstanceOf(BadRequestException);
    });

    it('lists who you blocked, with a deleted account still shown', async () => {
      const me = await makeCustomer('أنا');
      const them = await makeCustomer('هم');
      await service.block(me, String(them._id));
      await customerModel.deleteOne({ _id: them._id });

      const { blocked } = await service.listBlocks(me);

      expect(blocked).toHaveLength(1);
      expect(blocked[0].name).toBe('حساب محذوف');
    });

    it('a signed-out viewer has nothing hidden', async () => {
      expect(await service.invisibleIdsFor(null)).toEqual([]);
    });
  });
});

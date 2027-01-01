import mongoose, { Model, Types } from 'mongoose';
import { MongoMemoryServer } from 'mongodb-memory-server';
import { AccountDeletionService, DELETED_CUSTOMER_NAME } from './account-deletion.service';
import { Customer, CustomerDocument, CustomerSchema } from './schemas/customer.schema';
import { CustomerOtp, CustomerOtpDocument, CustomerOtpSchema } from './schemas/customer-otp.schema';
import { CustomerToken, CustomerTokenDocument, CustomerTokenSchema } from './schemas/customer-token.schema';
import {
  ProfessionalFile,
  ProfessionalFileDocument,
  ProfessionalFileSchema,
} from '../professionals/schemas/professional-file.schema';
import {
  ProfessionalRequest,
  ProfessionalRequestDocument,
  ProfessionalRequestSchema,
} from '../professionals/schemas/professional-request.schema';
import {
  CustomerRequest,
  CustomerRequestDocument,
  CustomerRequestSchema,
} from '../requests/schemas/request.schema';
import { CustomerBlock, CustomerBlockDocument, CustomerBlockSchema } from '../moderation/schemas/block.schema';
import { ContentReport, ContentReportDocument, ContentReportSchema } from '../moderation/schemas/report.schema';

// Deletion is the one operation in this codebase that cannot be checked by
// reading the code it runs: what matters is what is left behind in seven
// other collections, so every test here asserts on the database afterwards.
describe('AccountDeletionService', () => {
  let mongod: MongoMemoryServer;
  let service: AccountDeletionService;
  let customerModel: Model<CustomerDocument>;
  let otpModel: Model<CustomerOtpDocument>;
  let tokenModel: Model<CustomerTokenDocument>;
  let fileModel: Model<ProfessionalFileDocument>;
  let leadModel: Model<ProfessionalRequestDocument>;
  let orderModel: Model<CustomerRequestDocument>;
  let blockModel: Model<CustomerBlockDocument>;
  let reportModel: Model<ContentReportDocument>;

  const businessId = new Types.ObjectId();

  beforeAll(async () => {
    mongod = await MongoMemoryServer.create();
    await mongoose.connect(mongod.getUri());

    customerModel = mongoose.model(Customer.name, CustomerSchema) as unknown as Model<CustomerDocument>;
    otpModel = mongoose.model(CustomerOtp.name, CustomerOtpSchema) as unknown as Model<CustomerOtpDocument>;
    tokenModel = mongoose.model(CustomerToken.name, CustomerTokenSchema) as unknown as Model<CustomerTokenDocument>;
    fileModel = mongoose.model(ProfessionalFile.name, ProfessionalFileSchema) as unknown as Model<ProfessionalFileDocument>;
    leadModel = mongoose.model(ProfessionalRequest.name, ProfessionalRequestSchema) as unknown as Model<ProfessionalRequestDocument>;
    orderModel = mongoose.model(CustomerRequest.name, CustomerRequestSchema) as unknown as Model<CustomerRequestDocument>;
    blockModel = mongoose.model(CustomerBlock.name, CustomerBlockSchema) as unknown as Model<CustomerBlockDocument>;
    reportModel = mongoose.model(ContentReport.name, ContentReportSchema) as unknown as Model<ContentReportDocument>;

    service = new AccountDeletionService(
      customerModel,
      otpModel,
      tokenModel,
      fileModel,
      leadModel,
      orderModel,
      blockModel,
      reportModel,
    );
  }, 60_000);

  afterAll(async () => {
    await mongoose.disconnect();
    await mongod.stop();
  });

  beforeEach(async () => {
    await Promise.all([
      customerModel.deleteMany({}),
      otpModel.deleteMany({}),
      tokenModel.deleteMany({}),
      fileModel.deleteMany({}),
      leadModel.deleteMany({}),
      orderModel.deleteMany({}),
      blockModel.deleteMany({}),
      reportModel.deleteMany({}),
    ]);
  });

  async function makeCustomer(name = 'ماهر'): Promise<CustomerDocument> {
    return customerModel.create({
      name,
      email: `${name}-${Date.now()}-${Math.random()}@example.com`,
      passwordHash: 'x',
      phone: '+966550000000',
      emailVerified: true,
    });
  }

  async function makeOrder(customer: CustomerDocument, stage: string) {
    return orderModel.create({
      businessId,
      customerId: customer._id,
      customerName: customer.name,
      customerNote: 'عندي حساسية فستق',
      customerPhone: customer.phone,
      items: [{ itemType: 'product', itemId: new Types.ObjectId(), label: 'دواء', quantity: 1, unitPrice: 3 }],
      stage,
      status: stage === 'new' ? 'new' : 'handled',
    });
  }

  it('removes the account itself', async () => {
    const customer = await makeCustomer();

    await service.deleteAccount(customer);

    expect(await customerModel.findById(customer._id)).toBeNull();
  });

  it('ends every session and unused code, so no token outlives the account', async () => {
    const customer = await makeCustomer();
    await tokenModel.create({
      tokenHash: 'hash-1',
      customerId: customer._id,
      expiresAt: new Date(Date.now() + 60_000),
    });
    await otpModel.create({
      codeHash: 'code-1',
      customerId: customer._id,
      purpose: 'verify_email',
      expiresAt: new Date(Date.now() + 60_000),
    });

    await service.deleteAccount(customer);

    expect(await tokenModel.countDocuments({ customerId: customer._id })).toBe(0);
    expect(await otpModel.countDocuments({ customerId: customer._id })).toBe(0);
  });

  it('deletes the CV and the photo', async () => {
    const customer = await makeCustomer();
    for (const kind of ['cv', 'photo'] as const) {
      await fileModel.create({
        token: `token-${kind}`,
        customerId: customer._id,
        kind,
        contentType: 'application/pdf',
        fileName: 'cv.pdf',
        size: 4,
        data: Buffer.from('abcd'),
      });
    }

    const summary = await service.deleteAccount(customer);

    expect(summary.filesDeleted).toBe(2);
    expect(await fileModel.countDocuments({ customerId: customer._id })).toBe(0);
  });

  // Both directions: the leads they sent carry their name and phone, and the
  // leads they received carry someone else's.
  it('deletes leads sent and received', async () => {
    const customer = await makeCustomer('صاحب الحساب');
    const other = await makeCustomer('شخص آخر');
    await leadModel.create({
      professionalId: other._id,
      customerId: customer._id,
      customerName: customer.name,
      customerPhone: customer.phone,
      profession: 'painter',
    });
    await leadModel.create({
      professionalId: customer._id,
      customerId: other._id,
      customerName: other.name,
      customerPhone: other.phone,
      profession: 'painter',
    });

    const summary = await service.deleteAccount(customer);

    expect(summary.leadsDeleted).toBe(2);
    expect(await leadModel.countDocuments({})).toBe(0);
  });

  // The shop's record survives; the person on it does not.
  it('keeps completed orders but scrubs the customer off them', async () => {
    const customer = await makeCustomer();
    const order = await makeOrder(customer, 'completed');
    await orderModel.updateOne(
      { _id: order._id },
      { $set: { rating: { stars: 5, comment: 'ممتازين', ratedAt: new Date() } } },
    );

    const summary = await service.deleteAccount(customer);

    const after = await orderModel.findById(order._id).lean();
    expect(after).not.toBeNull();
    expect(after!.customerId).toBeNull();
    expect(after!.customerName).toBe(DELETED_CUSTOMER_NAME);
    expect(after!.customerNote).toBeNull();
    expect(after!.customerPhone).toBe('');
    // The stars stay — they are the shop's average — but not the words.
    expect(after!.rating?.stars).toBe(5);
    expect(after!.rating?.comment).toBeNull();
    expect(summary.ordersAnonymized).toBe(1);
  });

  it('cancels orders still in flight, so no shop waits for someone who is gone', async () => {
    const customer = await makeCustomer();
    const pending = await makeOrder(customer, 'confirmed');
    const done = await makeOrder(customer, 'completed');

    const summary = await service.deleteAccount(customer);

    const afterPending = await orderModel.findById(pending._id).lean();
    expect(afterPending!.stage).toBe('cancelled');
    expect(afterPending!.cancelledBy).toBe('customer');
    expect(summary.ordersCancelled).toBe(1);

    // A finished order is not reopened to be cancelled.
    expect((await orderModel.findById(done._id).lean())!.stage).toBe('completed');
  });

  it('clears blocks in both directions', async () => {
    const customer = await makeCustomer();
    const other = await makeCustomer('آخر');
    await blockModel.create({ customerId: customer._id, blockedId: other._id });
    await blockModel.create({ customerId: other._id, blockedId: customer._id });

    await service.deleteAccount(customer);

    expect(await blockModel.countDocuments({})).toBe(0);
  });

  // Otherwise a reported professional could clear their own file by getting
  // the complainant to delete their account.
  it('keeps reports they filed, detached from them', async () => {
    const customer = await makeCustomer();
    const report = await reportModel.create({
      reporterId: customer._id,
      targetType: 'professional',
      targetId: String(new Types.ObjectId()),
      reason: 'offensive',
      status: 'new',
    });

    await service.deleteAccount(customer);

    const after = await reportModel.findById(report._id).lean();
    expect(after).not.toBeNull();
    expect(after!.reporterId).toBeNull();
  });

  // The guarantee the whole feature rests on: nothing anywhere still points
  // at this person by id.
  it('leaves nothing pointing back at the account', async () => {
    const customer = await makeCustomer();
    await makeOrder(customer, 'new');
    await tokenModel.create({ tokenHash: 'h', customerId: customer._id, expiresAt: new Date(Date.now() + 1000) });

    await service.deleteAccount(customer);

    const id = customer._id;
    expect(await customerModel.countDocuments({ _id: id })).toBe(0);
    expect(await orderModel.countDocuments({ customerId: id })).toBe(0);
    expect(await leadModel.countDocuments({ $or: [{ customerId: id }, { professionalId: id }] })).toBe(0);
    expect(await fileModel.countDocuments({ customerId: id })).toBe(0);
    expect(await tokenModel.countDocuments({ customerId: id })).toBe(0);
    expect(await otpModel.countDocuments({ customerId: id })).toBe(0);
    expect(await blockModel.countDocuments({ $or: [{ customerId: id }, { blockedId: id }] })).toBe(0);
    expect(await reportModel.countDocuments({ reporterId: id })).toBe(0);
  });
});

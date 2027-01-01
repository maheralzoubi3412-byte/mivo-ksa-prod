import mongoose from 'mongoose';
import { Test, TestingModule } from '@nestjs/testing';
import { MongoMemoryServer } from 'mongodb-memory-server';
import { MongooseModule } from '@nestjs/mongoose';
import { ModerationModule } from './moderation.module';
import { ModerationService } from './moderation.service';
import { CustomersModule } from '../customers/customers.module';
import { AccountDeletionService } from '../customers/account-deletion.service';
import { ProfessionalsModule } from '../professionals/professionals.module';
import { ProfessionalsService } from '../professionals/professionals.service';

// The same guard app-boot.spec.ts gives the whole app, narrowed to the three
// modules this feature rewired — and narrow on purpose: app-boot.spec.ts
// cannot compile while src/weather/weather.service.ts has type errors of its
// own, so the broad check is currently dark and these modules would ship
// unverified behind it.
//
// What it catches is the mistake this shape invites. ModerationModule imports
// CustomersModule for the Customer model and the guards; ProfessionalsModule
// imports ModerationModule for block filtering; and CustomersModule, which
// both of them sit on top of, needs five schemas belonging to those same
// modules in order to delete an account. Reaching for either module from
// CustomersModule to get them would be a cycle that only shows up at boot.
describe('moderation wiring', () => {
  let mongod: MongoMemoryServer;
  let moduleRef: TestingModule | undefined;

  beforeAll(async () => {
    mongod = await MongoMemoryServer.create();
  }, 60_000);

  afterAll(async () => {
    await moduleRef?.close();
    await mongoose.disconnect();
    await mongod.stop();
  }, 60_000);

  it('resolves across customers, moderation and professionals without a cycle', async () => {
    moduleRef = await Test.createTestingModule({
      imports: [
        MongooseModule.forRoot(mongod.getUri()),
        CustomersModule,
        ModerationModule,
        ProfessionalsModule,
      ],
    }).compile();

    // Each of the three services that crosses a module boundary, asked for by
    // type: a missing export or an unresolvable dependency throws here.
    expect(moduleRef.get(ModerationService)).toBeInstanceOf(ModerationService);
    expect(moduleRef.get(AccountDeletionService)).toBeInstanceOf(AccountDeletionService);
    expect(moduleRef.get(ProfessionalsService)).toBeInstanceOf(ProfessionalsService);
  }, 60_000);
});

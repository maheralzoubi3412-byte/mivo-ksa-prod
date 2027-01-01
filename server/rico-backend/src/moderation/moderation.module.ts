import { MiddlewareConsumer, Module, NestModule, RequestMethod } from '@nestjs/common';
import { MongooseModule } from '@nestjs/mongoose';
import { ContentReport, ContentReportSchema } from './schemas/report.schema';
import { CustomerBlock, CustomerBlockSchema } from './schemas/block.schema';
import { CustomerRequest, CustomerRequestSchema } from '../requests/schemas/request.schema';
import { ModerationService } from './moderation.service';
import { ModerationController, OwnerModerationController } from './moderation.controller';
import { CustomersModule } from '../customers/customers.module';
import { MailerModule } from '../mailer/mailer.module';
import { AccountsModule } from '../accounts/accounts.module';
import { reportLimiter } from '../common/middleware/rate-limiters';

@Module({
  imports: [
    MongooseModule.forFeature([
      { name: ContentReport.name, schema: ContentReportSchema },
      { name: CustomerBlock.name, schema: CustomerBlockSchema },
      { name: CustomerRequest.name, schema: CustomerRequestSchema },
    ]),
    // For the Customer model and the two customer guards. CustomersModule
    // doesn't import this one back, so there's no cycle.
    CustomersModule,
    MailerModule,
    // For the Account model behind SessionGuard, which protects the owner
    // dashboard's half of this module. Without it the guard has nothing to
    // look the session's account up in, and the app fails to boot — see
    // moderation-wiring.spec.ts.
    AccountsModule,
  ],
  controllers: [ModerationController, OwnerModerationController],
  providers: [ModerationService],
  exports: [ModerationService, MongooseModule],
})
export class ModerationModule implements NestModule {
  configure(consumer: MiddlewareConsumer) {
    consumer.apply(reportLimiter).forRoutes({ path: 'moderation/reports', method: RequestMethod.POST });
  }
}

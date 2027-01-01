import { MiddlewareConsumer, Module, NestModule, RequestMethod } from '@nestjs/common';
import { MongooseModule } from '@nestjs/mongoose';
import { Customer, CustomerSchema } from './schemas/customer.schema';
import { CustomerOtp, CustomerOtpSchema } from './schemas/customer-otp.schema';
import { CustomerToken, CustomerTokenSchema } from './schemas/customer-token.schema';
import { ProfessionalFile, ProfessionalFileSchema } from '../professionals/schemas/professional-file.schema';
import {
  ProfessionalRequest,
  ProfessionalRequestSchema,
} from '../professionals/schemas/professional-request.schema';
import { CustomerRequest, CustomerRequestSchema } from '../requests/schemas/request.schema';
import { CustomerBlock, CustomerBlockSchema } from '../moderation/schemas/block.schema';
import { ContentReport, ContentReportSchema } from '../moderation/schemas/report.schema';
import { CustomersService } from './customers.service';
import { AccountDeletionService } from './account-deletion.service';
import { CustomersController } from './customers.controller';
import { CustomerAuthGuard, OptionalCustomerAuthGuard } from './customer-auth.guard';
import { MailerModule } from '../mailer/mailer.module';
import {
  customerEmailLimiter,
  customerIpLimiter,
  customerOtpSendLimiter,
} from '../common/middleware/rate-limiters';

@Module({
  imports: [
    MongooseModule.forFeature([
      { name: Customer.name, schema: CustomerSchema },
      { name: CustomerOtp.name, schema: CustomerOtpSchema },
      { name: CustomerToken.name, schema: CustomerTokenSchema },
      // Registered here, rather than reached through their own modules, so
      // that deleting an account doesn't make this module depend on half the
      // app — ProfessionalsModule and ModerationModule both import this one,
      // and importing them back would be a cycle. Schema registration is by
      // name on the one connection, so these are the same models those
      // modules use.
      { name: ProfessionalFile.name, schema: ProfessionalFileSchema },
      { name: ProfessionalRequest.name, schema: ProfessionalRequestSchema },
      { name: CustomerRequest.name, schema: CustomerRequestSchema },
      { name: CustomerBlock.name, schema: CustomerBlockSchema },
      { name: ContentReport.name, schema: ContentReportSchema },
    ]),
    MailerModule,
  ],
  controllers: [CustomersController],
  providers: [CustomersService, AccountDeletionService, CustomerAuthGuard, OptionalCustomerAuthGuard],
  exports: [MongooseModule, CustomersService, AccountDeletionService, CustomerAuthGuard, OptionalCustomerAuthGuard],
})
export class CustomersModule implements NestModule {
  configure(consumer: MiddlewareConsumer) {
    // Every endpoint that takes an email and either checks a credential or
    // sends mail is capped twice: by IP and by the target address. The
    // per-address cap is what stops someone using a stranger's inbox as a
    // mailbomb target, which an IP cap alone wouldn't.
    consumer
      .apply(customerIpLimiter, customerEmailLimiter)
      .forRoutes(
        { path: 'customer/auth/login', method: RequestMethod.POST },
        { path: 'customer/auth/verify-email', method: RequestMethod.POST },
        { path: 'customer/auth/reset-password', method: RequestMethod.POST },
      );

    consumer
      .apply(customerIpLimiter, customerOtpSendLimiter)
      .forRoutes(
        { path: 'customer/auth/register', method: RequestMethod.POST },
        { path: 'customer/auth/resend-otp', method: RequestMethod.POST },
        { path: 'customer/auth/forgot-password', method: RequestMethod.POST },
      );
  }
}

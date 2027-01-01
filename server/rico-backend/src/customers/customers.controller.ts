import { Body, Controller, Delete, Get, Patch, Post, UseGuards } from '@nestjs/common';
import { CustomersService, toProfile } from './customers.service';
import { AccountDeletionService } from './account-deletion.service';
import { RegisterCustomerDto } from './dto/register-customer.dto';
import { LoginCustomerDto } from './dto/login-customer.dto';
import { VerifyOtpDto } from './dto/verify-otp.dto';
import { ResendOtpDto } from './dto/resend-otp.dto';
import { CustomerForgotPasswordDto } from './dto/forgot-password.dto';
import { CustomerResetPasswordDto } from './dto/reset-password.dto';
import { UpdateCustomerProfileDto } from './dto/update-profile.dto';
import { CustomerAuthGuard } from './customer-auth.guard';
import { CurrentCustomer, CustomerToken } from '../common/decorators/current-customer.decorator';
import { CustomerDocument } from './schemas/customer.schema';

// The app's own auth, mounted under /customer/auth so it can't be confused
// with /auth (the owner/vendor dashboards' cookie-session login).
@Controller('customer/auth')
export class CustomersController {
  constructor(
    private readonly customersService: CustomersService,
    private readonly accountDeletionService: AccountDeletionService,
  ) {}

  // Returns only "a code was emailed" — never a session. The token comes
  // from /verify-email, once the address is proven.
  @Post('register')
  register(@Body() dto: RegisterCustomerDto) {
    return this.customersService.register(dto);
  }

  @Post('verify-email')
  verifyEmail(@Body() dto: VerifyOtpDto) {
    return this.customersService.verifyEmail(dto.email, dto.code);
  }

  @Post('resend-otp')
  resendOtp(@Body() dto: ResendOtpDto) {
    return this.customersService.resendOtp(dto.email, dto.purpose, dto.brand);
  }

  @Post('login')
  login(@Body() dto: LoginCustomerDto) {
    return this.customersService.login(dto.email, dto.password, dto.brand);
  }

  @Post('forgot-password')
  forgotPassword(@Body() dto: CustomerForgotPasswordDto) {
    return this.customersService.forgotPassword(dto.email, dto.brand);
  }

  @Post('reset-password')
  resetPassword(@Body() dto: CustomerResetPasswordDto) {
    return this.customersService.resetPassword(dto.email, dto.code, dto.password);
  }

  @UseGuards(CustomerAuthGuard)
  @Get('me')
  me(@CurrentCustomer() customer: CustomerDocument) {
    return toProfile(customer);
  }

  @UseGuards(CustomerAuthGuard)
  @Patch('me')
  updateProfile(@CurrentCustomer() customer: CustomerDocument, @Body() dto: UpdateCustomerProfileDto) {
    return this.customersService.updateProfile(customer, dto);
  }

  // App Store guideline 5.1.1(v): deletable from inside the app, in one
  // call, with nothing to confirm by email afterwards. The app asks the
  // question; by the time this runs the answer is yes.
  //
  // DELETE on the same path as GET/PATCH 'me' on purpose — it is the same
  // resource, and a POST to /delete-account would invite a second, softer
  // meaning for it.
  @UseGuards(CustomerAuthGuard)
  @Delete('me')
  deleteAccount(@CurrentCustomer() customer: CustomerDocument) {
    return this.accountDeletionService.deleteAccount(customer);
  }

  @UseGuards(CustomerAuthGuard)
  @Post('logout')
  logout(@CustomerToken() token: string) {
    return this.customersService.logout(token);
  }
}

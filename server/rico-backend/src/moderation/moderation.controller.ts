import {
  Body,
  Controller,
  Delete,
  Get,
  Param,
  Patch,
  Post,
  Query,
  Req,
  UseGuards,
} from '@nestjs/common';
import { Request } from 'express';
import { Types } from 'mongoose';
import { ModerationService } from './moderation.service';
import { CreateReportDto } from './dto/create-report.dto';
import { ResolveReportDto } from './dto/resolve-report.dto';
import { ListReportsDto } from './dto/list-reports.dto';
import { CustomerAuthGuard, OptionalCustomerAuthGuard } from '../customers/customer-auth.guard';
import { CurrentCustomer } from '../common/decorators/current-customer.decorator';
import { AccountId } from '../common/decorators/account-id.decorator';
import { SessionGuard } from '../common/guards/session.guard';
import { RequireApp } from '../common/decorators/require-app.decorator';
import { CustomerDocument } from '../customers/schemas/customer.schema';
import { publicBaseUrl } from '../common/utils/base-url.util';
import { REPORT_REASONS, REPORT_REASON_LABELS } from './moderation.constants';

// What the app needs to satisfy App Store guideline 1.2: report content,
// block a person, see who you have blocked.
@Controller('moderation')
export class ModerationController {
  constructor(private readonly moderationService: ModerationService) {}

  // The reasons the app shows in its sheet, so adding one here doesn't need
  // an app release.
  @Get('reasons')
  reasons() {
    return {
      reasons: REPORT_REASONS.map((reason) => ({ reason, label: REPORT_REASON_LABELS[reason] })),
    };
  }

  // Open to signed-out users on purpose — see ContentReport.reporterId. The
  // IP rate limiter on this route is what holds in their place.
  @UseGuards(OptionalCustomerAuthGuard)
  @Post('reports')
  report(@Body() dto: CreateReportDto, @Req() req: Request) {
    const reporter = (req.customer as CustomerDocument | undefined) ?? null;
    return this.moderationService.report(dto, reporter, {
      baseUrl: publicBaseUrl(req),
      brand: typeof req.query.brand === 'string' ? req.query.brand : undefined,
    });
  }

  @UseGuards(CustomerAuthGuard)
  @Get('blocks')
  listBlocks(@CurrentCustomer() customer: CustomerDocument) {
    return this.moderationService.listBlocks(customer);
  }

  @UseGuards(CustomerAuthGuard)
  @Post('blocks/:customerId')
  block(@CurrentCustomer() customer: CustomerDocument, @Param('customerId') targetId: string) {
    return this.moderationService.block(customer, targetId);
  }

  @UseGuards(CustomerAuthGuard)
  @Delete('blocks/:customerId')
  unblock(@CurrentCustomer() customer: CustomerDocument, @Param('customerId') targetId: string) {
    return this.moderationService.unblock(customer, targetId);
  }
}

// The other half: the queue a human works through. Same guards as the rest
// of /owner, and mounted here rather than on OwnerController so the whole
// moderation story stays in one module.
@Controller('owner/reports')
@UseGuards(SessionGuard)
@RequireApp('owner')
export class OwnerModerationController {
  constructor(private readonly moderationService: ModerationService) {}

  @Get()
  list(@Query() query: ListReportsDto) {
    return this.moderationService.listReports(query.status, query.page ?? 1, query.limit ?? 30);
  }

  @Get('summary')
  summary() {
    return this.moderationService.reportsSummary();
  }

  @Patch(':id')
  resolve(@Param('id') id: string, @Body() dto: ResolveReportDto, @AccountId() accountId: string) {
    return this.moderationService.resolveReport(
      id,
      dto.decision,
      dto.resolution ?? null,
      new Types.ObjectId(accountId),
    );
  }
}

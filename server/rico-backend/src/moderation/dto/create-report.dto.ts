import { IsIn, IsOptional, IsString, MaxLength, MinLength } from 'class-validator';
import { REPORT_REASONS, REPORT_TARGETS, ReportReason, ReportTarget } from '../moderation.constants';

export class CreateReportDto {
  @IsIn(REPORT_TARGETS as unknown as string[])
  targetType: ReportTarget;

  // Not @IsMongoId: a 'business' target can be a Google place id, which is
  // not an ObjectId. The service checks the id against the right collection.
  @IsString()
  @MinLength(1)
  @MaxLength(120)
  targetId: string;

  @IsIn(REPORT_REASONS as unknown as string[])
  reason: ReportReason;

  @IsOptional()
  @IsString()
  @MaxLength(500)
  note?: string;
}

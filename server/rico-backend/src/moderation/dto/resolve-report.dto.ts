import { IsIn, IsOptional, IsString, MaxLength } from 'class-validator';

export class ResolveReportDto {
  // Only the two terminal decisions: 'new' and 'reviewed' are states the
  // queue moves through on its own, not verdicts a human posts.
  @IsIn(['actioned', 'dismissed'])
  decision: 'actioned' | 'dismissed';

  @IsOptional()
  @IsString()
  @MaxLength(500)
  resolution?: string;
}

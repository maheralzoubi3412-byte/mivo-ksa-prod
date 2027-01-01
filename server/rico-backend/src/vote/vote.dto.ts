import { Type } from 'class-transformer';
import { ArrayMaxSize, ArrayMinSize, IsArray, IsInt, IsLatitude, IsLongitude, IsNumber, IsOptional, IsString, Matches, Max, MaxLength, Min, ValidateNested } from 'class-validator';

/// The page is on our domain and anyone may create one, so it can show a
/// shop's name but not carry somebody's link.
const NO_LINKS = /^(?!.*(?:https?:|www\.|:\/\/)).*\S.*$/iu;

export class VoteOptionDto {
  @IsString()
  @MaxLength(80)
  @Matches(NO_LINKS)
  name: string;

  @IsOptional()
  @IsString()
  @MaxLength(160)
  @Matches(NO_LINKS)
  address?: string;

  @IsLatitude()
  lat: number;

  @IsLongitude()
  lng: number;

  @IsOptional()
  @IsNumber()
  @Min(0)
  @Max(5)
  rating?: number;
}

export class CreateVoteDto {
  @IsArray()
  @ArrayMinSize(2)
  @ArrayMaxSize(4)
  @ValidateNested({ each: true })
  @Type(() => VoteOptionDto)
  options: VoteOptionDto[];
}

export class CastVoteDto {
  @Type(() => Number)
  @IsInt()
  @Min(0)
  @Max(3)
  option: number;
}

import { Transform, Type } from 'class-transformer';
import { IsBoolean, IsIn, IsLatitude, IsLongitude, IsNumber, IsOptional, IsString, Max, MaxLength, Min } from 'class-validator';

export class SearchBusinessDto {
  @Type(() => Number)
  @IsLatitude()
  lat: number;

  @Type(() => Number)
  @IsLongitude()
  lng: number;

  @IsOptional()
  @Type(() => Number)
  @IsNumber()
  @Min(1)
  @Max(50000)
  radius?: number = 3000;

  @IsOptional()
  @IsString()
  categorySlug?: string;

  @IsOptional()
  @IsIn(['nearest', 'cheapest', 'open_now', 'best_rated'])
  rank?: string = 'nearest';

  /// Brand/place name the user named explicitly ("ستاربكس") — routes the
  /// Google fallback to Text Search, which can actually match a name.
  @IsOptional()
  @IsString()
  @MaxLength(60)
  brandHint?: string;

  /// Arabic label for a free-text category outside our fixed slugs (the
  /// classifier's `other` case, e.g. "محل عطور") — used as the text query.
  @IsOptional()
  @IsString()
  @MaxLength(60)
  label?: string;

  /// What they want inside the category — a dish, a cuisine, a feature
  /// ("مندي", "جلسات خارجية"). Narrows our own results to shops whose name
  /// or menu mentions it, and goes into Google's text query.
  @IsOptional()
  @IsString()
  @MaxLength(40)
  keyword?: string;

  /// A neighbourhood they named instead of "near me" ("النرجس"). We have no
  /// coordinates for it, so our own rows are matched by district/address
  /// over a wider radius, and Google is asked for "… في النرجس".
  @IsOptional()
  @IsString()
  @MaxLength(40)
  area?: string;

  @IsOptional()
  @Type(() => Number)
  @IsNumber()
  @Min(1)
  @Max(50)
  limit?: number = 8;

  // Conditions, on top of whatever `rank` orders by: "مطعم مندي رخيص وفاتح
  // هلأ وتقييمه منيح" is one order and two conditions.

  @IsOptional()
  // From `obj`: by the time `value` gets here the pipe's implicit conversion
  // has made the string "false" true.
  @Transform(({ obj }) => obj.openNow === true || obj.openNow === 'true')
  @IsBoolean()
  openNow?: boolean;

  @IsOptional()
  @Type(() => Number)
  @IsNumber()
  @Min(1)
  @Max(5)
  minRating?: number;

  /// Riyals, for the dish they named or a typical item on the menu.
  @IsOptional()
  @Type(() => Number)
  @IsNumber()
  @Min(0.1)
  @Max(100000)
  maxPrice?: number;

  /// Metres they won't go beyond ("ما بدي أبعد من ٢ كيلو"). Also turns off
  /// the automatic widening.
  @IsOptional()
  @Type(() => Number)
  @IsNumber()
  @Min(100)
  @Max(50000)
  maxDistance?: number;
}

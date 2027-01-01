import { IsMongoId } from 'class-validator';

export class BlockCustomerDto {
  // Always a Customer: blocking is person-to-person. A shop is reported, not
  // blocked — it has no way to reach you.
  @IsMongoId()
  customerId: string;
}

import { Prop, Schema, SchemaFactory } from '@nestjs/mongoose';
import { HydratedDocument, Schema as MongooseSchema, Types } from 'mongoose';

export type CustomerBlockDocument = HydratedDocument<CustomerBlock>;

// "I never want to see this person again." Separate from a report on
// purpose: a report asks MIVO to judge, a block asks nothing of anyone
// and takes effect immediately for the one person who made it.
//
// Its own collection rather than an array on Customer so the list can't grow
// a document without bound, and so the reverse lookup — "has this person
// blocked me?", which the request path needs — is an index hit.
@Schema({ timestamps: true, collection: 'customer_blocks' })
export class CustomerBlock {
  @Prop({ type: MongooseSchema.Types.ObjectId, ref: 'Customer', required: true, index: true })
  customerId: Types.ObjectId;

  @Prop({ type: MongooseSchema.Types.ObjectId, ref: 'Customer', required: true, index: true })
  blockedId: Types.ObjectId;
}

export const CustomerBlockSchema = SchemaFactory.createForClass(CustomerBlock);
// Blocking twice is the same block, not two.
CustomerBlockSchema.index({ customerId: 1, blockedId: 1 }, { unique: true });

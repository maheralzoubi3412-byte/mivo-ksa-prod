import { Prop, Schema, SchemaFactory } from '@nestjs/mongoose';
import { HydratedDocument } from 'mongoose';

export const VOTE_LIFETIME_SECONDS = 3 * 24 * 60 * 60;

export interface VoteOption {
  name: string;
  address: string | null;
  lat: number;
  lng: number;
  rating: number | null;
}

/// "وين نروح؟" between friends. Holds places and random voter ids, nothing
/// about who asked or who voted, and removes itself after three days.
@Schema({ collection: 'votes', versionKey: false })
export class Vote {
  @Prop({ required: true, unique: true })
  code: string;

  @Prop({ type: [Object], required: true })
  options: VoteOption[];

  @Prop({ type: [{ voter: String, option: Number, _id: false }], default: [] })
  votes: { voter: string; option: number }[];

  @Prop({ type: Date, default: () => new Date(), expires: VOTE_LIFETIME_SECONDS })
  createdAt: Date;
}

export type VoteDocument = HydratedDocument<Vote>;
export const VoteSchema = SchemaFactory.createForClass(Vote);

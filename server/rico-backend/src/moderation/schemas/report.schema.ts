import { Prop, Schema, SchemaFactory } from '@nestjs/mongoose';
import { HydratedDocument, Schema as MongooseSchema, Types } from 'mongoose';
import {
  REPORT_REASONS,
  REPORT_STATUSES,
  REPORT_TARGETS,
  ReportReason,
  ReportStatus,
  ReportTarget,
} from '../moderation.constants';

export type ContentReportDocument = HydratedDocument<ContentReport>;

// One person's complaint about one piece of user-published content: a
// business card, a rating comment, a shop listing.
//
// Its own collection rather than a counter on the reported document, because
// a report has to survive what it is about — a card taken down still has to
// show why, and the person who reported it has to be reachable if the
// decision is appealed.
@Schema({ timestamps: true, collection: 'content_reports' })
export class ContentReport {
  // Null when the complaint came from a signed-out user. Reporting is open to
  // them on purpose: the person most likely to see an abusive card is someone
  // browsing without an account, and a login wall there means the content
  // stays up.
  @Prop({ type: MongooseSchema.Types.ObjectId, ref: 'Customer', default: null, index: true })
  reporterId: Types.ObjectId | null;

  @Prop({ type: String, required: true, enum: REPORT_TARGETS, index: true })
  targetType: ReportTarget;

  // The reported document's id: a Customer for 'professional', a
  // CustomerRequest for 'review', a Business for 'business'. Kept as a string
  // rather than a ref because the three point at different collections.
  @Prop({ type: String, required: true, index: true })
  targetId: string;

  @Prop({ type: String, required: true, enum: REPORT_REASONS })
  reason: ReportReason;

  @Prop({ type: String, default: null, trim: true, maxlength: 500 })
  note: string | null;

  // What the content said when it was reported. Without it a card edited
  // between the report and the review reads as innocent, and the queue
  // becomes unusable.
  @Prop({ type: String, default: null, maxlength: 2000 })
  snapshot: string | null;

  @Prop({ type: String, required: true, enum: REPORT_STATUSES, default: 'new', index: true })
  status: ReportStatus;

  // Which staff account closed it, and what they decided. Both null while the
  // report is waiting.
  @Prop({ type: MongooseSchema.Types.ObjectId, ref: 'Account', default: null })
  reviewedBy: Types.ObjectId | null;

  @Prop({ type: Date, default: null })
  reviewedAt: Date | null;

  @Prop({ type: String, default: null, trim: true, maxlength: 500 })
  resolution: string | null;
}

export const ContentReportSchema = SchemaFactory.createForClass(ContentReport);
// The owner queue's one query: what is still waiting, oldest first, because
// the 24-hour clock starts at creation.
ContentReportSchema.index({ status: 1, createdAt: 1 });
// "How many distinct people reported this?" — the auto-hide check, and the
// per-reporter daily cap.
ContentReportSchema.index({ targetType: 1, targetId: 1, reporterId: 1, createdAt: -1 });

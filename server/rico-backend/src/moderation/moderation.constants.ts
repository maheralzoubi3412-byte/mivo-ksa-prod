// Why someone reported a card or a review. A closed list, not free text, so
// the owner's queue can be sorted and counted — the free-text `note` is where
// the reporter says the rest.
export const REPORT_REASONS = [
  'offensive',   // لغة مسيئة أو بذيئة
  'spam',        // إعلانات مكررة أو نصب
  'fake',        // بطاقة منتحلة أو بيانات كاذبة
  'illegal',     // خدمة أو محتوى مخالف للقانون
  'other',
] as const;
export type ReportReason = (typeof REPORT_REASONS)[number];

export const REPORT_REASON_LABELS: Record<ReportReason, string> = {
  offensive: 'لغة مسيئة',
  spam: 'إعلانات أو نصب',
  fake: 'بطاقة منتحلة',
  illegal: 'محتوى مخالف',
  other: 'سبب آخر',
};

// What was reported. 'professional' is someone's business card, 'review' is a
// rating comment left on an order, 'business' is a shop listing.
export const REPORT_TARGETS = ['professional', 'review', 'business'] as const;
export type ReportTarget = (typeof REPORT_TARGETS)[number];

export const REPORT_STATUSES = ['new', 'reviewed', 'actioned', 'dismissed'] as const;
export type ReportStatus = (typeof REPORT_STATUSES)[number];

// App Store guideline 1.2 asks for action on objectionable content within 24
// hours. The owner dashboard sorts by this, and the report email exists so
// nobody has to be watching the dashboard for the clock to start.
export const REPORT_SLA_HOURS = 24;

// One person can only report the same card so many times a day — otherwise
// the queue is a weapon rather than a safety valve.
export const MAX_REPORTS_PER_TARGET_PER_DAY = 3;

// A card that collects this many distinct reporters is hidden from search on
// the spot and waits for a human, rather than staying up until someone reads
// the queue. Distinct reporters, not reports: three taps from one angry
// customer is one opinion.
export const AUTO_HIDE_REPORTER_THRESHOLD = 3;

// The write-time half of App Store guideline 1.2: text a user publishes —
// a business card's headline and bio, the note on a request, the comment on
// a rating — is refused outright when it carries slurs or sexual abuse.
//
// Deliberately a small, high-precision list rather than a big one. Every
// entry here is a word with no innocent reading in a trades directory, so a
// hit can block a save without a human looking at it. A broad list would
// instead refuse real work — Arabic roots for "حمار" (donkey) and "كلب"
// (dog) are livestock to a vet and insults to everyone else, so neither is
// in it. What slips through is what `reports` and the owner's queue are for:
// this filter stops the obvious, humans handle the arguable.
//
// Contact details are blocked separately, and for a different reason: a card
// that routes customers off-platform leaves no order, no rating and nobody
// to answer to.

// Normalizes the forms Arabic text arrives in so one spelling catches the
// rest: tashkeel dropped, alef/ya/ta-marbuta folded, tatweel removed, and
// letters repeated for emphasis ("زفففت") collapsed to one.
export function normalizeArabic(text: string): string {
  return text
    .toLowerCase()
    .replace(/[ؐ-ًؚ-ٰٟۖ-ۭ]/g, '')
    .replace(/ـ/g, '')
    .replace(/[آأإٱ]/g, 'ا')
    .replace(/ى/g, 'ي')
    .replace(/ة/g, 'ه')
    .replace(/(.)\1{2,}/g, '$1')
    .replace(/[٠-٩]/g, (d) => String(String(d).charCodeAt(0) - 0x0660))
    .trim();
}

// Latin letters and digits people substitute to slip a word past a filter:
// "f*ck", "sh1t", "ز.ف.ت". Punctuation and digits inside a word are folded
// away before matching, which is why the list below holds plain spellings.
function deobfuscate(text: string): string {
  return text
    .replace(/[0٠]/g, 'o')
    .replace(/[1!|]/g, 'i')
    .replace(/[3]/g, 'e')
    .replace(/[4@]/g, 'a')
    .replace(/[5]/g, 's')
    .replace(/[7]/g, 'h')
    .replace(/[^\p{L}\p{N}\s]/gu, '');
}

// Sexual and slur vocabulary only. Each is matched as a whole word, so
// "شرموطة" is caught and an unrelated word that merely contains the letters
// is not.
const BANNED_WORDS = [
  // عربي
  'شرموط', 'شرموطه', 'شراميط', 'قحبه', 'قحاب', 'عاهره', 'عاهرات',
  'منيوك', 'منيوكه', 'كسمك', 'كسمها', 'كسختك', 'طيز', 'زبي', 'زبك',
  'نيك', 'ينيك', 'متناك', 'متناكه', 'لوطي', 'خول', 'خوال',
  // English
  'fuck', 'fucking', 'fucker', 'motherfucker', 'cunt', 'whore', 'slut',
  'bitch', 'bastard', 'faggot', 'nigger', 'retard', 'rape', 'rapist',
  // Self-censored spellings, listed rather than derived: dropping the vowel
  // out of every entry above by rule would turn 'rape' into 'rp' and start
  // refusing honest sentences. These are the few that are actually written.
  'fck', 'fuk', 'btch', 'sh1t', 'nigga',
];

// Built once: a word-boundary alternation over the normalized list.
const BANNED_PATTERN = new RegExp(
  `(?:^|\\s)(${BANNED_WORDS.map((w) => normalizeArabic(w)).join('|')})(?:$|\\s)`,
  'u',
);

/** True when the text carries a slur or sexual abuse from the list above. */
export function containsProfanity(text: string | null | undefined): boolean {
  if (!text) return false;
  const haystack = ` ${deobfuscate(normalizeArabic(text)).replace(/\s+/g, ' ')} `;
  return BANNED_PATTERN.test(haystack);
}

// Phone numbers (local 07/05 and +962/+966 forms), emails, @handles and bare
// domains. A professional's phone reaches customers through the request flow,
// which is what ties a job to a person who can be reported.
const CONTACT_PATTERNS: RegExp[] = [
  /(?:\+|00)\s?9\d{2}[\s-]?\d[\s-]?\d{3}[\s-]?\d{4}/,
  /\b0\s?[1-9](?:[\s-]?\d){7,9}\b/,
  /[\p{L}\d._%+-]+@[\p{L}\d.-]+\.\p{L}{2,}/u,
  /\b(?:wa\.me|whatsapp|t\.me|telegram|instagram|snapchat|tiktok)\b/i,
  /\b[\p{L}\d-]+\.(?:com|net|org|jo|sa|me|io|co)\b/iu,
  /(?:^|\s)@[\p{L}\d._]{3,}/u,
];

/** True when the text hides a way to be contacted outside the app. */
export function containsContactDetails(text: string | null | undefined): boolean {
  if (!text) return false;
  const haystack = normalizeArabic(text);
  return CONTACT_PATTERNS.some((pattern) => pattern.test(haystack));
}

export type TextRejection = 'profanity' | 'contact_details';

/**
 * Checks one piece of user-published text. Returns null when it may be saved,
 * or which rule it broke.
 *
 * `allowContact` is for the fields where a phone number is the point (the
 * account's own phone), as opposed to the ones where it is an escape hatch.
 */
export function checkUserText(
  text: string | null | undefined,
  { allowContact = false }: { allowContact?: boolean } = {},
): TextRejection | null {
  if (!text || !text.trim()) return null;
  if (containsProfanity(text)) return 'profanity';
  if (!allowContact && containsContactDetails(text)) return 'contact_details';
  return null;
}

export const TEXT_REJECTION_MESSAGES: Record<TextRejection, string> = {
  profanity: 'فيه كلام غير لائق بالنص — عدّله وجرّب مرة ثانية.',
  contact_details:
    'ما ينفع تحط رقم أو حساب تواصل بالنص. رقمك يوصل للعميل لما يطلبك من التطبيق.',
};

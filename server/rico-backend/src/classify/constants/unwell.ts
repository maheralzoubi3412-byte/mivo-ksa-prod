// "أنا مريض" with nothing else said. Painkiller, clinic or emergency room is
// the customer's call, not a guess — the prompt says so, and the model still
// searched for a pharmacy one time in a few. Fixed, like constants/distress.
import { normalizeArabic } from '../../learning/constants/normalize';

const UNWELL = /^(?:(?:والله|انا|اني|حاسس حالي|حاسه حالي|احس اني|حاس اني|كتير|شوي)\s+)*(?:مريض|مريضه|موجوع|موجوعه)(?:\s+(?:كتير|مره|حيل|شوي|اليوم|الحين|والله|جدا))*$/u;

export function isUnwell(message: string): boolean {
  return UNWELL.test(normalizeArabic(message).replace(/[^\p{L}\s]/gu, ' ').replace(/\s+/g, ' ').trim());
}

export const UNWELL_REPLY =
  'سلامتك، ما تشوف شر 🤍 وش أقرب شي يساعدك؟\n💊 صيدلية\n🩺 عيادة\n🏥 مستشفى\nقل لي وأدلّك على الأقرب، وإذا الألم قوي لا تنتظر وراجع دكتور.';

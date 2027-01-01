import { checkUserText, containsContactDetails, containsProfanity } from './profanity';

// This filter is the one piece of moderation that runs on every save, so the
// tests that matter most are the ones asserting what it lets through: a
// filter that refuses honest work gets switched off.
describe('profanity', () => {
  describe('what it catches', () => {
    it('catches a slur written plainly', () => {
      expect(containsProfanity('انت شرموط')).toBe(true);
      expect(containsProfanity('you fucking idiot')).toBe(true);
    });

    it('sees through tashkeel, tatweel and stretched letters', () => {
      expect(containsProfanity('يا شرمـــوط')).toBe(true);
      expect(containsProfanity('شرمووووط')).toBe(true);
    });

    it('sees through digit and punctuation substitution', () => {
      expect(containsProfanity('f*ck off')).toBe(true);
      expect(containsProfanity('b1tch')).toBe(true);
    });
  });

  describe('what it leaves alone', () => {
    // The whole reason the list is short. Every one of these is a real thing
    // a tradesperson writes about their work.
    it.each([
      'دهانات داخلية وخارجية، خبرة ١٥ سنة',
      'تصليح مكيفات وثلاجات، خدمة سريعة',
      'نجار موبيليا — غرف نوم ومطابخ',
      'بيطري: علاج الحمير والكلاب والخيل',
      'أسعارنا منافسة والشغل مضمون',
      'Electrical work, 10 years experience',
    ])('allows %s', (text) => {
      expect(containsProfanity(text)).toBe(false);
      expect(checkUserText(text)).toBeNull();
    });
  });

  describe('contact details', () => {
    it.each([
      'اتصل على 0550123456',
      'واتساب +966550123456',
      'راسلني على ahmad@example.com',
      'انستغرام @ahmad_paint',
      'موقعنا shop.com',
    ])('catches %s', (text) => {
      expect(containsContactDetails(text)).toBe(true);
      expect(checkUserText(text)).toBe('contact_details');
    });

    // Numbers are everywhere in a trade description; only ones shaped like a
    // phone number count.
    it.each([
      'خبرة 15 سنة في الدهان',
      'السعر يبدأ من 25 دينار',
      'نشتغل من 8 الصبح لـ 6 المسا',
    ])('allows %s', (text) => {
      expect(containsContactDetails(text)).toBe(false);
    });

    it('allows a phone where a phone is the point', () => {
      expect(checkUserText('0550123456', { allowContact: true })).toBeNull();
    });
  });

  it('passes empty and absent text', () => {
    expect(checkUserText(null)).toBeNull();
    expect(checkUserText(undefined)).toBeNull();
    expect(checkUserText('   ')).toBeNull();
  });
});

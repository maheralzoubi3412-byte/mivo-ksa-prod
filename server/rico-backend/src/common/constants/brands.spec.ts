import { buildSystemPrompt } from '../../classify/constants/classify.constants';
import { buildComposePrompt } from '../../compose/constants/compose.constants';
import { buildVocabHint } from '../../transcribe/constants/transcribe.constants';
import { BRANDS, brandFor, priceLabel } from './brands';

describe('the prompts of a brand', () => {
  it('answers MIVO in Saudi', () => {
    const prompt = buildSystemPrompt(brandFor('rico'));
    expect(prompt).toContain('أنت "MIVO"، مساعد سعودي');
    expect(prompt).toContain('باللهجة السعودية بس');
    expect(buildComposePrompt(brandFor('rico'))).toContain('أنت "MIVO"، مساعد سعودي');
  });

  it('interpolates every hole in both prompts', () => {
    const brand = brandFor('rico');
    const prompt = buildSystemPrompt(brand);
    expect(prompt).not.toContain('${');
    expect(buildComposePrompt(brand)).not.toContain('${');
    // the category enum and MAX_INTENTS are interpolated, not literal text
    expect(prompt).toContain('restaurant, cafe, pharmacy');
    expect(prompt).toContain('بحد أقصى 3');
  });

  it('seeds Whisper with the brand’s own high street', () => {
    expect(buildVocabHint(brandFor('rico'))).toContain('البيك');
  });

  // Clients already installed send no brand field at all; they must keep
  // getting the original Saudi MIVO rather than being re-dialected.
  it('falls back to MIVO in Saudi for a missing or unknown slug', () => {
    for (const slug of [undefined, '', 'not-a-brand']) {
      expect(buildSystemPrompt(brandFor(slug))).toContain('أنت "MIVO"، مساعد سعودي');
      expect(buildVocabHint(brandFor(slug))).toContain('البيك');
    }
  });
});

describe('currency', () => {
  it('labels a price in the currency of the brand that asked', () => {
    expect(priceLabel(12, 'rico')).toBe('12 ر.س');
  });

  it('falls back to the default market, never to a bare number', () => {
    // A stale client sends no brand, or one this deployment has not heard
    // of. Answering in riyals is the old behaviour and stays correct for
    // every MIVO build already installed.
    expect(priceLabel(5)).toBe('5 ر.س');
    expect(priceLabel(5, 'who-knows')).toBe('5 ر.س');
  });

  it('gives every brand both an Arabic symbol and an ISO code', () => {
    // web-offers asks Google in the ISO code; the customer reads the symbol.
    for (const [slug, brand] of Object.entries(BRANDS)) {
      expect(brand.currency).toMatch(/[؀-ۿ]/);
      expect(brand.currencyCode).toMatch(/^[A-Z]{3}$/);
      expect(slug).toMatch(/^[a-z-]+$/);
    }
  });
});

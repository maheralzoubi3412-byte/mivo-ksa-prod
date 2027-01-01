// Multi-intent LLM classifier constants. The category enums live in
// categories.ts and the prompt text in prompts/saudi.prompt.ts; this file
// fills it in for the asking brand.

import { Brand } from '../../common/constants/brands';
import { learnedExamplesBlock } from '../../learning/constants/lessons.registry';
import { buildSaudiSystemPrompt } from './prompts/saudi.prompt';

export { CATEGORIES, MAX_INTENTS, OTHER_TAG_KEYS, RANKS } from './categories';
export { SAUDI_CLARIFY_REPLY } from './prompts/saudi.prompt';

/** The classifier prompt, in the brand's name.
 *
 * The lessons the owner approved are appended last, after the JSON contract:
 * they are corrections to the rules above them, and a correction read last is
 * the one the model actually applies. The block is empty until somebody
 * approves a first lesson, so this changes nothing on a fresh install. */
export function buildSystemPrompt(brand: Brand): string {
  return `${buildSaudiSystemPrompt(brand.name)}${learnedExamplesBlock(brand.dialect)}`;
}


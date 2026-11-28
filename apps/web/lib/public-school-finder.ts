import { slugSchema } from './contracts.ts';

export const SCHOOL_LOOKUP_INPUT_LIMIT = 128;
export const SCHOOL_LOOKUP_RECOVERY = '/find-school/invalid-code';

/** Finder-only tolerance for pasted codes; canonical public routes stay exact. */
export function schoolLookupDestination(query: URLSearchParams): string {
  const codes = query.getAll('school');
  if (codes.length !== 1 || codes[0].length > SCHOOL_LOOKUP_INPUT_LIMIT) return SCHOOL_LOOKUP_RECOVERY;

  const pasted = codes[0].trim();
  // Check ASCII before case folding so a confusable cannot become a valid code.
  if (!/^[A-Za-z0-9-]+$/.test(pasted)) return SCHOOL_LOOKUP_RECOVERY;
  const canonical = slugSchema.safeParse(pasted.toLowerCase());
  return canonical.success ? '/schools/' + canonical.data : SCHOOL_LOOKUP_RECOVERY;
}

import { z } from 'zod';
import { slugSchema } from './contracts.ts';

const unsafeCharacters = /[<>\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/u;
const address = /(?:[a-z][a-z0-9+.-]*:\s*\/\/|(?:javascript|data|mailto|tel|sms|http|https):|\bwww\.|(?<!:)\/{2}\s*[a-z0-9]|\b[a-z0-9-]+(?:\.[a-z0-9-]+)*\.(?:[a-z]{2,24}|xn--[a-z0-9-]+)(?:\b|\/)|[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,})/i;
// Match Java String.strip for the whitespace that remains after rejecting controls and separators.
const edgeSpaces = /^[ \u1680\u2000-\u2006\u2008-\u200A\u205F\u3000]+|[ \u1680\u2000-\u2006\u2008-\u200A\u205F\u3000]+$/gu;
const plainText = (max: number) => z.string().max(max)
  .refine((value) => !unsafeCharacters.test(value) && !address.test(value), 'Use plain text without links, addresses, markup or line breaks.')
  .transform((value) => value.replace(edgeSpaces,''))
  .pipe(z.string().min(1));

const heading = plainText(100);
export const schoolHomepageBlock = z.discriminatedUnion('kind', [
  z.strictObject({kind: z.literal('ABOUT'), heading, body: plainText(600)}),
  z.strictObject({kind: z.literal('ADMISSIONS'), heading, body: plainText(600)}),
  z.strictObject({kind: z.literal('FAQ'), heading, entries: z.array(z.strictObject({
    question: plainText(120), answer: plainText(400),
  })).min(1).max(6)}),
]);
export const schoolHomepageBlocks = z.array(schoolHomepageBlock).max(3)
  .refine((blocks) => new Set(blocks.map(({kind}) => kind)).size === blocks.length, 'Use each section at most once.');
export type SchoolHomepageBlock = z.output<typeof schoolHomepageBlock>;
export const publicSchoolHomepage = z.strictObject({slug:slugSchema,blocks:schoolHomepageBlocks});

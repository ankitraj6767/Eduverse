import { z } from 'zod';

export const LIBRARY_READ = 'library.read';
export const LIBRARY_MANAGE = 'library.manage';
export const LIBRARY_BATCH = 24;
const clean = /^[^\p{Cc}\p{Cf}]+$/u;
const revision = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const revisionField = z.string().regex(/^(?:0|[1-9]\d{0,15})$/).transform(Number)
  .pipe(revision.max(Number.MAX_SAFE_INTEGER - 1));
export const staffLibraryTitleStates = ['DRAFT', 'PUBLISHED', 'ARCHIVED'] as const;
export const staffLibraryTitleStateLabels = { DRAFT: 'Draft', PUBLISHED: 'Published', ARCHIVED: 'Archived' } as const;
const state = z.enum(staffLibraryTitleStates);
const safeTitle = z.string().trim().min(1).max(180).regex(clean);
const safeAuthor = z.string().trim().min(1).max(160).regex(clean);
const accessionCode = z.string().regex(/^[A-Z0-9][A-Z0-9.-]{0,39}$/);
const isbn13 = z.string().regex(/^97[89]\d{10}$/);

export const staffLibraryBook = z.object({id: z.uuid(), title: safeTitle, author: safeAuthor.nullable(), isbn: isbn13.nullable(),
  state, revision, activeCopies: z.number().int().min(0).max(Number.MAX_SAFE_INTEGER)});
export const staffLibraryCopy = z.object({id: z.uuid(), accessionCode, status: z.enum(['ACTIVE','RETIRED']), revision});
export const libraryAccessionRecord=z.strictObject({bookId:z.uuid(),accessionCode,
  status:staffLibraryCopy.shape.status,revision});
export type LibraryAccessionRecord=z.output<typeof libraryAccessionRecord>;
export type StaffLibraryBook = z.output<typeof staffLibraryBook>;
export type StaffLibraryCopy = z.output<typeof staffLibraryCopy>;
export const newStaffBook = z.object({
  title: safeTitle, author: z.union([safeAuthor, z.literal('').transform(() => null)]),
  isbn: z.string().trim().max(24).transform((value, ctx) => {
    const canonical = canonicalIsbn(value);
    if (canonical === undefined) {
      ctx.addIssue({code:'custom', message:'Enter a valid ISBN-10 or ISBN-13.'});
      return z.NEVER;
    }
    return canonical;
  }),
});
export const changeStaffBook = z.object({state, expectedRevision: revisionField});
export const retireStaffCopy = z.object({expectedRevision: revisionField});
export const newStaffCopy = z.string().trim().regex(/^[a-zA-Z0-9][a-zA-Z0-9.-]{0,39}$/).transform((value) => value.toUpperCase())
  .pipe(accessionCode);

export const staffLibraryQuery = z.strictObject({
  search: z.string().trim().max(80).refine((value) => !value || clean.test(value))
    .transform((value) => value || undefined).optional(),
  after: z.uuid().optional(),
  state: state.optional(),
});
export const copyLibraryQuery = z.strictObject({after: z.uuid().optional()});
export type StaffLibraryQuery = z.output<typeof staffLibraryQuery>;
export function staffBookTransitions(from: StaffLibraryBook['state']): StaffLibraryBook['state'][] {
  return from === 'ARCHIVED' ? [] : [from === 'DRAFT' ? 'PUBLISHED' : 'DRAFT', 'ARCHIVED'];
}

export function canonicalIsbn(value: string): string | undefined | null {
  const trimmed = value.trim();
  if (!trimmed) return null;
  const code = trimmed.replace(/[ -]/g, '').toUpperCase();
  const digit = (stem: string) => String((10 - [...stem].reduce((sum, ch, index) =>
    sum + Number(ch) * (index % 2 === 0 ? 1 : 3), 0) % 10) % 10);
  if (/^\d{9}[\dX]$/.test(code)) {
    if ([...code].reduce((sum, ch, index) => sum + (ch === 'X' ? 10 : Number(ch)) * (10 - index), 0) % 11 !== 0)
      return undefined;
    const stem = '978' + code.slice(0, 9);
    return stem + digit(stem);
  }
  return isbn13.safeParse(code).success && digit(code.slice(0, 12)) === code[12] ? code : undefined;
}

export function librarySearchParams(view: StaffLibraryQuery) {
  return new URLSearchParams({...(view.search ? {search: view.search} : {}), ...(view.state ? {state: view.state} : {}),
    ...(view.after ? {after: view.after} : {})});
}
export function librarySearchTerm(raw: string) {
  return canonicalIsbn(raw) ?? raw;
}

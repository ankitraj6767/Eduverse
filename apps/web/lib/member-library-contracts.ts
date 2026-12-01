import { z } from 'zod';

export const MEMBER_LIBRARY_PAGE = 24;
export const memberLibraryCapabilitySchema = z.object({ enabled: z.boolean() });
const cursor = z.uuid().refine((value) => value === value.toLowerCase());
const noControls = (text: string) => !/[\p{Cc}\p{Cf}]/u.test(text);
const display = (max: number) => z.string().trim().min(1).max(max).refine(noControls);
const querySchema = z.object({
  // The existing Browse link uses the exact empty value; a blank typed search is not Browse.
  search: z.string().max(80).refine(noControls).refine((text) => text === '' || text.trim() !== '').transform((text) => text.trim()),
  after: cursor.optional(),
});
export const memberLibraryBookSchema = z.object({
  cursor, title: display(180), author: display(160).nullable(), isbn: z.string().regex(/^97[89]\d{10}$/).nullable(),
  activeCopies: z.number().int().min(0).max(Number.MAX_SAFE_INTEGER),
});
export const memberLibraryPageSchema = z.array(memberLibraryBookSchema).max(MEMBER_LIBRARY_PAGE + 1);
export type MemberLibraryQuery = z.output<typeof querySchema>;
export type MemberLibraryBook = z.output<typeof memberLibraryBookSchema>;

export function memberLibrarySelection(query: Record<string, string | string[] | undefined>) {
  if (query.search === undefined && query.after === undefined) return { kind: 'landing' } as const;
  const selection = querySchema.safeParse(query);
  return selection.success ? { kind: 'query', query: selection.data } as const : { kind: 'invalid' } as const;
}

export function orderedMemberLibraryPage(items: MemberLibraryBook[], after?: string) {
  let previous = after;
  for (const item of items) {
    if (previous && item.cursor <= previous) return false;
    previous = item.cursor;
  }
  return true;
}

export function memberLibraryUrl(school: string, query?: MemberLibraryQuery) {
  const base = '/workspace/' + school + '/my-library';
  return !query ? base : base + '?' + new URLSearchParams({
    search: query.search, ...(query.after ? { after: query.after } : {}),
  });
}

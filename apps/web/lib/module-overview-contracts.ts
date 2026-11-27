import { z } from 'zod';
import { schoolModuleLabel, type ModuleSetting } from './school-module-contracts.ts';

export const moduleOverviewQuery = z.strictObject({
  q: z.string().max(64).regex(/^[\p{L}\p{N} _-]*$/u).transform((value) => value.trim()).optional(),
  state: z.enum(['all', 'enabled', 'disabled']).optional(),
});
type Filter = z.output<typeof moduleOverviewQuery>;

export function filterSchoolModules(rows: readonly ModuleSetting[], { q, state }: Filter) {
  const query = (q ?? '').toLowerCase();
  return rows.filter((row) =>
    (state === undefined || state === 'all' || row.enabled === (state === 'enabled')) &&
    (!query || row.key.includes(query) || schoolModuleLabel(row.key).toLowerCase().includes(query)));
}

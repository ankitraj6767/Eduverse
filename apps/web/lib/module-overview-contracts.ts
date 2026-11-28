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

// Narrow presentation hints, not an entitlement graph. These exact two pairs
// are enforced by SchoolLibraryReservations.scope and SchoolEventRegistration.scopeEnabled.
const KNOWN_PREREQUISITES = [
  ['library_reservations', 'library'],
  ['event_registration', 'calendar'],
] as const;

/** Use the same authorized, unfiltered settings response for both flags. */
export function disabledModulePrerequisites(rows: readonly ModuleSetting[]) {
  const blockers = new Map<string, string>();
  for (const [feature, prerequisite] of KNOWN_PREREQUISITES) {
    const featureRows = rows.filter(({ key }) => key === feature);
    const prerequisiteRows = rows.filter(({ key }) => key === prerequisite);
    // A missing or ambiguous setting is not evidence that anything is disabled.
    if (featureRows.length === 1 && prerequisiteRows.length === 1 &&
        featureRows[0].enabled && !prerequisiteRows[0].enabled) {
      blockers.set(feature, prerequisite);
    }
  }
  return blockers;
}

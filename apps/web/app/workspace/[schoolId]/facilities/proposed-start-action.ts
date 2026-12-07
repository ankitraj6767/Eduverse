'use server';

import { headers } from 'next/headers';
import { ApiError, memberships, response } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { facilityCaps, facilityItem } from '../../../../lib/facility-contracts';
import { openFacility } from '../../../../lib/facility-ticket';
import { validFacilityOffsets } from '../../../../lib/facility-time';
import { readProposedStartJson, reviewProposedStart, reviewProposedWindow, type ProposedStartResult, type ProposedWindowResult } from './proposed-start-review';

const proposedClockAccess = {
  sameOrigin: async () => (await headers()).get('origin') === appOrigin(),
  async open(school: string, selection: string) {
    const token = await sessionToken();
    if (!token) return null;
    const membership = (await memberships(token)).find(({ id }) => id === school);
    if (!membership?.permissions.includes('facilities.catalog.read')) return null;
    const selected = await openFacility(key(), selection, token, school);
    if (selected?.kind !== 'detail') return null;
    const { category, facility } = selected;
    const base = '/api/v1/schools/' + school + '/facilities';
    return {
      scope: { category, facility },
      capability: async () => {
        try {
          return facilityCaps.parse(await readProposedStartJson(await response(base + '/capabilities', token)));
        } catch (error) {
          if (error instanceof ApiError && [401, 403, 404].includes(error.status))
            return { canReadCatalogue: false, schoolToday: '', timezone: '' };
          throw error;
        }
      },
      venue: async () => facilityItem.parse(await readProposedStartJson(
        await response(base + '/categories/' + category + '/items/' + facility, token),
      )),
    };
  },
  offsets: validFacilityOffsets,
};

export async function checkProposedStart(raw: unknown): Promise<ProposedStartResult> {
  return reviewProposedStart(raw, proposedClockAccess);
}

export async function checkProposedWindow(raw: unknown): Promise<ProposedWindowResult> {
  return reviewProposedWindow(raw, proposedClockAccess);
}

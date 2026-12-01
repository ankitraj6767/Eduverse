'use server';

import { headers } from 'next/headers';
import { z } from 'zod';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import {
  createSportsTeam, openSportsReview, sealSportsReview, sportsTeamsAvailable, sportsUuid, teamDraft,
  SPORTS_TEAMS_MANAGE, type SportsTeamDraft,
} from '../../../../lib/sports-team-api';

type Stop = { kind: 'stop'; message: string };
export type SportsReview = Stop | { kind: 'review'; ticket: string; team: SportsTeamDraft };
export type SportsResult = Stop | { kind: 'created' };
const stop = (message: string): Stop => ({ kind: 'stop', message });
const denied = () => stop('This action is not available in this school workspace.');
const unseen = () => stop('We could not verify whether the team was created. Check the catalogue before trying again.');
const prepare = z.strictObject({ school: sportsUuid, team: teamDraft });
const confirm = z.strictObject({ school: sportsUuid, ticket: z.string().min(1).max(1800), confirmed: z.literal(true) });
const sameOrigin = async () => (await headers()).get('origin') === appOrigin();

async function manager(token: string, school: string) {
  const membership = (await memberships(token)).find(({ id }) => id === school);
  return membership?.permissions.includes(SPORTS_TEAMS_MANAGE) === true &&
    await sportsTeamsAvailable(token, school, membership.permissions);
}

export async function prepareSportsTeam(raw: unknown): Promise<SportsReview> {
  if (!await sameOrigin()) return denied();
  const input = prepare.safeParse(raw);
  if (!input.success) return stop('Enter a valid team code and label.');
  const { school, team } = input.data;
  const token = await sessionToken();
  if (!token) return denied();
  try {
    if (!await manager(token, school)) return denied();
    return { kind: 'review', team, ticket: await sealSportsReview(key(), token, school, team) };
  } catch { return stop('Could not prepare the review. No team was submitted.'); }
}

export async function confirmSportsTeam(raw: unknown): Promise<SportsResult> {
  if (!await sameOrigin()) return denied();
  const input = confirm.safeParse(raw);
  if (!input.success) return denied();
  const { school, ticket } = input.data;
  const token = await sessionToken();
  if (!token) return denied();
  const team = await openSportsReview(key(), token, school, ticket);
  if (!team) return stop('This review is no longer available. No team was submitted.');
  try {
    if (!await manager(token, school)) return denied();
  } catch { return stop('Could not recheck permission. No team was submitted.'); }
  try {
    await createSportsTeam(token, school, team);
    return { kind: 'created' };
  } catch (error) {
    if (error instanceof ApiError) {
      if ([401, 403, 404].includes(error.status)) return denied();
      if (error.status === 409) return stop('This team code is already in use. Check the catalogue.');
      if (error.status === 400) return stop('The school did not accept these team details.');
    }
    return unseen();
  }
}

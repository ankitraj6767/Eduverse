import 'server-only';

import { z } from 'zod';
import { ApiError, response } from './api';
import { memberTransportCapability, memberTransportStop } from './member-transport-contracts';

const base = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/my-transport';

export async function memberTransportEnabled(token: string, school: string) {
  return memberTransportCapability.parse(await (await response(base(school) + '/capabilities', token)).json()).enabled;
}

export async function currentMemberStop(token: string, school: string, child?: string) {
  const path = base(school) + (child ? '/children/' + z.uuid().parse(child) : '') + '/assignment';
  try {
    const assignment = await response(path, token);
    if (assignment.status !== 200 || assignment.headers.has('content-range')) {
      // A deferred or ranged response is not a complete current assignment, even if its JSON parses.
      await assignment.body?.cancel().catch(() => undefined);
      throw new ApiError(502);
    }
    return memberTransportStop.parse(await assignment.json());
  } catch (cause) {
    // No alternate route or student's stop is consulted when this exact assignment is absent.
    if (cause instanceof ApiError && cause.status === 404) return null;
    throw cause;
  }
}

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
    const media=assignment.headers.get('content-type')??'';
    if (assignment.status !== 200 || assignment.headers.has('content-range') || media.includes(',') ||
        !/^application\/json(?:\s*;|$)/iu.test(media)) {
      // A complete private assignment is one JSON document, not a ranged,
      // deferred, or ambiguously typed response from an intermediary.
      await assignment.body?.cancel().catch(() => undefined);
      throw new ApiError(502);
    }
    let payload:unknown;
    try {
      payload=await assignment.json();
    } catch(cause) {
      if(cause instanceof SyntaxError)throw new ApiError(502);
      throw cause;
    }
    const exact=memberTransportStop.safeParse(payload);
    if(!exact.success)throw new ApiError(502);
    return exact.data;
  } catch (cause) {
    // No alternate route or student's stop is consulted when this exact assignment is absent.
    if (cause instanceof ApiError && cause.status === 404) return null;
    throw cause;
  }
}

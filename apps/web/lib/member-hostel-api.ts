import 'server-only';

import { z } from 'zod';
import { ApiError, response } from './api';
import { memberHostelAllocation, memberHostelCapability, type MemberHostelAllocation } from './member-hostel-contracts';

const base = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/my-hostel';
type Allocation = { kind: 'allocated'; value: MemberHostelAllocation } | { kind: 'missing' } | { kind: 'unavailable' };

export async function memberHostelEnabled(token: string, school: string) {
  return memberHostelCapability.parse(await (await response(base(school) + '/capabilities', token)).json()).enabled;
}
export async function readMemberHostelAllocation(token: string, school: string, child?: string): Promise<Allocation> {
  const path = base(school) + (child ? '/children/' + z.uuid().parse(child) : '') + '/allocation';
  try { return { kind: 'allocated', value: memberHostelAllocation.parse(await (await response(path, token)).json()) }; }
  catch (cause) {
    if (cause instanceof ApiError) {
      if (cause.status === 404) return { kind: 'missing' };
      if ([401, 403].includes(cause.status)) throw cause;
    }
    return { kind: 'unavailable' };
  }
}

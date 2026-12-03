import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { assignedClassSchema } from './assigned-class-contracts';

export class IncompleteAssignedClasses extends Error {
  constructor() { super('Complete class assignments could not be verified'); }
}

export async function assignedClasses(token: string, schoolId: string, { requireCompleteResponse = false } = {}) {
  const result = await response('/api/v1/schools/' + schoolId + '/my-classes', token);
  if (requireCompleteResponse && (result.status !== 200 || result.headers.has('content-range'))) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteAssignedClasses();
  }
  return z.array(assignedClassSchema).max(400).parse(await result.json());
}

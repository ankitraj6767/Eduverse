import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { assignedClassSchema } from './assigned-class-contracts';

export async function assignedClasses(token: string, schoolId: string) {
  const result = await response('/api/v1/schools/' + schoolId + '/my-classes', token);
  return z.array(assignedClassSchema).max(400).parse(await result.json());
}

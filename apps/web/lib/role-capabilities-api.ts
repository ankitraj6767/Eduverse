import 'server-only';
import { response } from './api';
import { roleCapabilitiesSchema } from './role-capabilities';

export async function roleCapabilities(token: string, schoolId: string) {
  const result = await response('/api/v1/schools/' + schoolId + '/role-capabilities', token);
  return roleCapabilitiesSchema.parse(await result.json());
}

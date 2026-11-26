import 'server-only';
import { ApiError, response } from './api';
import { platformAccessSchema, provisionedSchoolSchema, type ProvisionSchoolInput } from './platform-contracts';

export async function platformAccess(token: string) {
  return platformAccessSchema.parse(await (await response('/api/v1/platform/access', token)).json());
}

export async function provisionPrivateSchool(token: string, input: ProvisionSchoolInput) {
  const result = await response('/api/v1/platform/schools', token, input, 'POST');
  if (result.status !== 201) throw new ApiError(result.status);
  const school = provisionedSchoolSchema.parse(await result.json());
  if (school.slug !== input.slug) throw new Error('Unexpected provisioned school slug');
  return school;
}

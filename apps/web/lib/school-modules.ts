import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { schoolIdSchema } from './contracts';

export const moduleKeySchema = z.string().max(40).regex(/^[a-z][a-z0-9-]*$/);
export const moduleSettingSchema = z.object({key: moduleKeySchema, enabled: z.boolean(), revision: z.number().int().nonnegative()});
export type ModuleSetting = z.infer<typeof moduleSettingSchema>;
const base = (id: string) => '/api/v1/schools/' + schoolIdSchema.parse(id) + '/modules';

export async function moduleSettings(token: string, school: string) {
  return z.array(moduleSettingSchema).max(100).parse(await (await response(base(school), token)).json());
}

export async function saveModuleSetting(token: string, school: string, key: string, enabled: boolean, expectedRevision: number) {
  const result = await response(base(school) + '/' + moduleKeySchema.parse(key), token, {enabled, expectedRevision}, 'PUT');
  const setting = moduleSettingSchema.parse(await result.json());
  if (setting.key !== key) throw new Error('Unexpected module response');
  return setting;
}

import 'server-only';
import { response } from './api';
import { schoolIdSchema } from './contracts';

import { moduleKeySchema, moduleSettingSchema, moduleSettingsSchema } from './school-module-contracts';
export { moduleKeySchema, moduleSettingSchema, type ModuleSetting } from './school-module-contracts';
const base = (id: string) => '/api/v1/schools/' + schoolIdSchema.parse(id) + '/modules';

export async function moduleSettings(token: string, school: string) {
  return moduleSettingsSchema.parse(await (await response(base(school), token)).json());
}

export async function saveModuleSetting(token: string, school: string, key: string, enabled: boolean, expectedRevision: number) {
  const result = await response(base(school) + '/' + moduleKeySchema.parse(key), token, {enabled, expectedRevision}, 'PUT');
  const setting = moduleSettingSchema.parse(await result.json());
  if (setting.key !== key) throw new Error('Unexpected module response');
  return setting;
}

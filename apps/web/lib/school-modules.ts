import 'server-only';
import { response } from './api';
import { schoolIdSchema } from './contracts';

import { moduleKeySchema, moduleSettingSchema, moduleSettingsSchema } from './school-module-contracts';
export { moduleKeySchema, moduleSettingSchema, type ModuleSetting } from './school-module-contracts';
const base = (id: string) => '/api/v1/schools/' + schoolIdSchema.parse(id) + '/modules';

export async function moduleSettings(token: string, school: string) {
  return moduleSettingsSchema.parse(await (await response(base(school), token)).json());
}

export class UnconfirmedModuleSetting extends Error {
  constructor() { super('Unconfirmed module setting'); }
}

export async function saveModuleSetting(token: string, school: string, key: string, enabled: boolean, expectedRevision: number) {
  const result = await response(base(school) + '/' + moduleKeySchema.parse(key), token, {enabled, expectedRevision}, 'PUT');
  if (result.status !== 200 || result.headers.has('Content-Range')) {
    await result.body?.cancel().catch(() => {});
    throw new UnconfirmedModuleSetting();
  }
  const payload: unknown = await result.json().catch(() => { throw new UnconfirmedModuleSetting(); });
  const setting = moduleSettingSchema.strict().safeParse(payload);
  if (!setting.success || setting.data.key !== key || setting.data.enabled !== enabled ||
      setting.data.revision !== expectedRevision + 1) throw new UnconfirmedModuleSetting();
  return setting.data;
}

import { z } from 'zod';

export const moduleKeySchema = z.string().max(40).regex(/^[a-z][a-z0-9_-]*$/);
export const moduleSettingSchema = z.object({
  key: moduleKeySchema,
  enabled: z.boolean(),
  revision: z.number().int().nonnegative(),
});
export const moduleSettingsSchema = z.array(moduleSettingSchema).max(100);
export type ModuleSetting = z.infer<typeof moduleSettingSchema>;

export function schoolModuleLabel(key: string) {
  return moduleKeySchema.parse(key).split(/[-_]+/).filter(Boolean)
    .map(word => word[0].toUpperCase() + word.slice(1)).join(' ');
}

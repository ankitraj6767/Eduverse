import { z } from 'zod';
import { MAX_ROLE_PERMISSIONS, ROLE_MANAGE_PERMISSION, rolePermissionKeySchema } from './contracts.ts';

const capabilitySchema = z.object({
  key: rolePermissionKeySchema.refine((key) => key !== ROLE_MANAGE_PERMISSION),
  groupName: z.string().trim().min(1).max(80),
  label: z.string().trim().min(1).max(100),
});

export const roleCapabilitiesSchema = z.array(capabilitySchema).max(200)
  .refine((items) => new Set(items.map(({ key }) => key)).size === items.length);

export type RoleCapability = z.infer<typeof capabilitySchema>;

export function catalogAllowsPermissions(catalog: readonly RoleCapability[], keys: readonly string[]): boolean {
  const available = new Set(catalog.map(({ key }) => key));
  return keys.length <= MAX_ROLE_PERMISSIONS && new Set(keys).size === keys.length &&
    keys.every((key) => key !== ROLE_MANAGE_PERMISSION && available.has(key));
}

export function canEditRole(effective: readonly string[], catalog: readonly RoleCapability[], keys: readonly string[]): boolean {
  // Role revisions replace all permissions. Do not let this screen mutate a
  // role if any existing permission is not currently selectable.
  return effective.includes(ROLE_MANAGE_PERMISSION) && catalogAllowsPermissions(catalog, keys);
}

export function groupRoleCapabilities(catalog: readonly RoleCapability[]) {
  const groups = new Map<string, RoleCapability[]>();
  for (const item of catalog) {
    const entries = groups.get(item.groupName);
    if (entries) entries.push(item);
    else groups.set(item.groupName, [item]);
  }
  return [...groups];
}

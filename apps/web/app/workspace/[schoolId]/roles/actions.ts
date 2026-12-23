'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, changeRoleAssignment, createRole, memberships, reviseRole } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { createRoleSchema, reviseRoleSchema, roleAssignmentSchema, ROLE_MANAGE_PERMISSION, schoolIdSchema } from '../../../../lib/contracts';
import { currentKnownRoleManager, exactRoleId, exactSchoolRole, knownRoleCapabilities } from '../../../../lib/exact-school-role-api';
import { roleCapabilities } from '../../../../lib/role-capabilities-api';
import { canEditRole, catalogAllowsPermissions } from '../../../../lib/role-capabilities';

export type RoleSaveState = {
  kind: 'idle' | 'error' | 'conflict' | 'success';
  message?: string;
  saved?: Awaited<ReturnType<typeof reviseRole>>;
};

export async function saveRole(rawSchoolId: string, rawRoleId: string | undefined, form: FormData): Promise<RoleSaveState> {
  if ((await headers()).get('origin') !== appOrigin()) return { kind: 'error', message: 'Request not permitted.' };
  const schoolId = schoolIdSchema.safeParse(rawSchoolId);
  const roleId = rawRoleId === undefined ? undefined : schoolIdSchema.safeParse(rawRoleId);
  if (!schoolId.success || roleId?.success === false || (roleId?.success && (!exactRoleId.safeParse(rawSchoolId).success || !exactRoleId.safeParse(roleId.data).success))) return { kind: 'error', message: 'Role not available.' };
  const token = await sessionToken();
  if (!token) return { kind: 'error', message: 'Sign in again before saving.' };
  const fields = { label: form.get('label'), permissions: form.getAll('permissions') };
  const requested = createRoleSchema.safeParse(fields);
  const revised = roleId ? reviseRoleSchema.safeParse({ ...fields, expectedRevision: form.get('expectedRevision') }) : undefined;
  if (!requested.success || revised?.success === false) return { kind: 'error', message: 'Enter a role name and select only valid permissions.' };

  const conflict: RoleSaveState = {
    kind: 'conflict',
    message: 'Someone saved a newer version of this role. Your changes were not saved. Copy anything you want to keep, then reload before editing again.',
  };
  const denied: RoleSaveState = { kind: 'error', message: 'You do not have permission to save this role.' };

  try {
    const school = roleId ? await currentKnownRoleManager(token, schoolId.data) : (await memberships(token)).find(({ id }) => id === schoolId.data);
    if (!school?.permissions.includes(ROLE_MANAGE_PERMISSION)) return denied;
    const catalog = await (roleId ? knownRoleCapabilities(token, schoolId.data) : roleCapabilities(token, schoolId.data));
    if (!catalogAllowsPermissions(catalog, requested.data.permissions)) return denied;
    let saved: Awaited<ReturnType<typeof reviseRole>>;
    if (roleId && revised?.success) {
      const current = await exactSchoolRole(token, schoolId.data, roleId.data);
      const fresh = await currentKnownRoleManager(token, schoolId.data);
      if (!fresh || await sessionToken() !== token || !canEditRole(fresh.permissions, catalog, current.permissions)) return denied;
      if (current.revision !== revised.data.expectedRevision) return conflict;
      try {
        saved = await reviseRole(token, schoolId.data, roleId.data, revised.data);
      } catch (error) {
        if (!(error instanceof ApiError && error.status === 409)) throw error;
        // Both name collisions and stale writes use 409. Check the latest revision before retrying.
        const prior = await currentKnownRoleManager(token, schoolId.data).catch(() => null);
        const latest = prior ? await exactSchoolRole(token, schoolId.data, roleId.data).catch(() => undefined) : undefined;
        const fresh = latest ? await currentKnownRoleManager(token, schoolId.data).catch(() => null) : null;
        if (!latest || !fresh || await sessionToken() !== token) {
          return { kind: 'error', message: 'We could not verify the current role. Reload before trying again.' };
        }
        if (latest.revision !== revised.data.expectedRevision) return conflict;
        return { kind: 'error', message: 'A role with that name already exists in this school.' };
      }
    } else {
      saved = await createRole(token, schoolId.data, requested.data);
    }
    revalidatePath('/workspace/' + schoolId.data + '/roles');
    return { kind: 'success', message: roleId ? 'Role updated.' : 'Role created.', saved };
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 409) return { kind: 'error', message: 'A role with that name already exists in this school.' };
      if (error.status === 400) return { kind: 'error', message: 'Check the role name and permissions, then try again.' };
      if (error.status === 401) return { kind: 'error', message: 'Sign in again before saving.' };
      if (error.status === 403 || error.status === 404) return denied;
    }
    return { kind: 'error', message: 'We could not confirm the save. Reload the role catalog to check before trying again.' };
  }
}

export type AssignmentState = { kind: 'idle' | 'success' | 'error'; message?: string };

export async function assignSchoolRole(rawSchoolId: string, rawRoleId: string, form: FormData): Promise<AssignmentState> {
  if ((await headers()).get('origin') !== appOrigin()) return { kind: 'error', message: 'Request not permitted.' };
  const schoolId = schoolIdSchema.safeParse(rawSchoolId);
  const roleId = schoolIdSchema.safeParse(rawRoleId);
  if (!schoolId.success || !roleId.success || !exactRoleId.safeParse(rawSchoolId).success || !exactRoleId.safeParse(rawRoleId).success) return { kind: 'error', message: 'This role is not available in this school.' };
  const input = roleAssignmentSchema.safeParse({ subject: form.get('subject'), operation: form.get('operation') });
  if (!input.success) return { kind: 'error', message: 'Enter the exact identity subject and choose whether to grant or revoke.' };
  const token = await sessionToken();
  const expired: AssignmentState = { kind: 'error', message: 'Sign in again before changing role access.' };
  const denied: AssignmentState = { kind: 'error', message: 'You do not have permission to change access to this role.' };
  const unavailable: AssignmentState = { kind: 'error', message: 'The role or existing school membership was not found. Check the identity subject and school.' };
  if (!token) return expired;
  try {
    const school = await currentKnownRoleManager(token, schoolId.data);
    if (!school) return denied;
    const role = await exactSchoolRole(token, schoolId.data, roleId.data);
    const catalog = await knownRoleCapabilities(token, schoolId.data);
    const fresh = await currentKnownRoleManager(token, schoolId.data);
    if (!fresh || await sessionToken() !== token || !canEditRole(fresh.permissions, catalog, role.permissions)) return denied;

    await changeRoleAssignment(token, schoolId.data, roleId.data, input.data);
    revalidatePath('/workspace');
    revalidatePath('/workspace/' + schoolId.data);
    revalidatePath('/workspace/' + schoolId.data + '/roles');
    return { kind: 'success', message: input.data.operation === 'grant' ? 'The member now has this role.' : 'The member no longer has this role.' };
  } catch (error) {
    if (error instanceof ApiError) {
      if (error.status === 400) return { kind: 'error', message: 'Check the identity subject before trying again.' };
      if (error.status === 401) return expired;
      if (error.status === 403) return denied;
      if (error.status === 404) return unavailable;
    }
    return { kind: 'error', message: 'We could not confirm the change. Check the identity subject before retrying the same action.' };
  }
}

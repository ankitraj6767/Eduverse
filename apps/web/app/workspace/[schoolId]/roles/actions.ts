'use server';

import { revalidatePath } from 'next/cache';
import { headers } from 'next/headers';
import { ApiError, createRole, memberships, reviseRole, roles } from '../../../../lib/api';
import { appOrigin, sessionToken } from '../../../../lib/auth';
import { canEditRole, createRoleSchema, reviseRoleSchema, ROLE_MANAGE_PERMISSION, schoolIdSchema } from '../../../../lib/contracts';

export type RoleSaveState = {
  kind: 'idle' | 'error' | 'conflict' | 'success';
  message?: string;
  saved?: Awaited<ReturnType<typeof reviseRole>>;
};

export async function saveRole(rawSchoolId: string, rawRoleId: string | undefined, form: FormData): Promise<RoleSaveState> {
  if ((await headers()).get('origin') !== appOrigin()) return { kind: 'error', message: 'Request not permitted.' };
  const schoolId = schoolIdSchema.safeParse(rawSchoolId);
  const roleId = rawRoleId === undefined ? undefined : schoolIdSchema.safeParse(rawRoleId);
  if (!schoolId.success || roleId?.success === false) return { kind: 'error', message: 'Role not available.' };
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
    const school = (await memberships(token)).find(({ id }) => id === schoolId.data);
    if (!school?.permissions.includes(ROLE_MANAGE_PERMISSION) ||
        !requested.data.permissions.every((key) => school.permissions.includes(key))) return denied;
    let saved: Awaited<ReturnType<typeof reviseRole>>;
    if (roleId && revised?.success) {
      const current = (await roles(token, schoolId.data)).find(({ id }) => id === roleId.data);
      if (!current || !canEditRole(school.permissions, current.permissions)) return denied;
      if (current.revision !== revised.data.expectedRevision) return conflict;
      try {
        saved = await reviseRole(token, schoolId.data, roleId.data, revised.data);
      } catch (error) {
        if (!(error instanceof ApiError && error.status === 409)) throw error;
        // Both name collisions and stale writes use 409. Check the latest revision before retrying.
        const latest = await roles(token, schoolId.data).then((list) => list.find(({ id }) => id === roleId.data)).catch(() => undefined);
        if (latest?.revision !== revised.data.expectedRevision) return conflict;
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

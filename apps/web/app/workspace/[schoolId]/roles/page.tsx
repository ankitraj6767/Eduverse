import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { activeSchoolMembers, ApiError, memberships, roles } from '../../../../lib/api';
import { sessionToken } from '../../../../lib/auth';
import { MEMBER_PAGE_SIZE, schoolMemberSubject } from '../../../../lib/member-contracts';
import { ROLE_MANAGE_PERMISSION, schoolIdSchema } from '../../../../lib/contracts';
import { currentKnownRoleManager, exactRoleId, exactSchoolRole, knownRoleCapabilities } from '../../../../lib/exact-school-role-api';
import { roleCapabilities } from '../../../../lib/role-capabilities-api';
import { canEditRole } from '../../../../lib/role-capabilities';
import { EduverseMark } from '../../../mark';
import { RoleForm } from './form';
import { RoleAssignment } from './assignment';

export const metadata: Metadata = { title: 'School roles', robots: { index: false, follow: false } };

export default async function SchoolRoles({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ edit?: string; memberAfter?: string }>;
}) {
  const id = schoolIdSchema.safeParse((await params).schoolId);
  const { edit, memberAfter } = await searchParams;
  if (!id.success || (edit !== undefined && (!exactRoleId.safeParse(edit).success || !exactRoleId.safeParse(id.data).success)) ||
      (memberAfter !== undefined && (!edit || !schoolMemberSubject.safeParse(memberAfter).success))) notFound();
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  const { school, entries, catalog, role } = await (async () => {
    try {
      const school = edit ? await currentKnownRoleManager(token, id.data) : (await memberships(token)).find((item) => item.id === id.data);
      if (!school?.permissions.includes(ROLE_MANAGE_PERMISSION)) notFound();
      if (edit) {
        const role = await exactSchoolRole(token, school.id, edit);
        const catalog = await knownRoleCapabilities(token, school.id);
        const fresh = await currentKnownRoleManager(token, school.id);
        if (!fresh || await sessionToken() !== token || !canEditRole(fresh.permissions, catalog, role.permissions)) notFound();
        return { school: fresh, entries: [], catalog, role };
      }
      const [entries, catalog] = await Promise.all([roles(token, school.id), roleCapabilities(token, school.id)]);
      return { school, entries, catalog, role: undefined };
    } catch (error) {
      if (error instanceof ApiError && error.status === 401) redirect('/workspace');
      if (error instanceof ApiError && (error.status === 403 || error.status === 404)) notFound();
      throw error;
    }
  })();
  const editable = (permissions: string[]) => canEditRole(school.permissions, catalog, permissions);
  if (edit && (!role || !editable(role.permissions))) notFound();
  const labels = new Map<string, string>([[ROLE_MANAGE_PERMISSION, 'Manage school roles'], ...catalog.map(({ key, label }): [string, string] => [key, label])]);
  const rolesPath = '/workspace/' + school.id + '/roles';
  const members = role ? await activeSchoolMembers(token, school.id, memberAfter).catch((error: unknown) => {
    if (error instanceof ApiError && error.status === 401) redirect('/workspace');
    if (error instanceof ApiError && (error.status === 403 || error.status === 404)) notFound();
    return null;
  }) : null;
  if (role) {
    const fresh = await currentKnownRoleManager(token, school.id).catch(() => null);
    if (!fresh || await sessionToken() !== token || !canEditRole(fresh.permissions, catalog, role.permissions)) notFound();
  }
  const memberPath = (roleId: string, after?: string) =>
    rolesPath + '?' + new URLSearchParams({ edit: roleId, ...(after ? { memberAfter: after } : {}) });

  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" className="workspace-main">
      <nav aria-label="Breadcrumb" className="breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={'/workspace/' + school.id}>{school.displayName}</Link>
        {role && <><span aria-hidden="true">/</span><Link href={rolesPath}>School roles</Link></>}
      </nav>
      <p className="eyebrow">Permissions</p><h1>{role ? 'Edit role' : 'School roles'}</h1>
      <p className="lead">{role ? 'Changes affect accounts that already have this role. Edit its permissions or change who has it.' :
        'Build roles from the permissions you already hold, then open a role to grant or revoke it.'}</p>
      <div className={role ? 'role-edit' : 'role-layout'}>
        {!role && <section aria-labelledby="role-catalog-label" className="panel">
          <h2 id="role-catalog-label">Role catalog</h2>
          {entries.length ? <ul className="role-list">{entries.map((item) => <li key={item.id}>
            <div><strong>{item.label}</strong>
              {item.permissions.length ? <ul aria-label="Included permissions" className="permission-list">
                {item.permissions.map((key) => <li key={key}>{labels.get(key) ?? key}</li>)}
              </ul> : <p className="hint">No permissions in this role.</p>}
              {!editable(item.permissions) && <p className="hint">{item.permissions.includes(ROLE_MANAGE_PERMISSION) ?
                'Protected administrator role' : 'Includes permissions not available for you to delegate'}</p>}
            </div>
            {editable(item.permissions) && <Link className="button secondary" aria-label={'Edit ' + item.label} href={rolesPath + '?' + new URLSearchParams({ edit: item.id })}>Edit</Link>}
          </li>)}</ul> : <p className="hint">No roles are listed for this school yet.</p>}
          {entries.length === 200 && <p className="hint">Showing the first 200 roles.</p>}
        </section>}
        <RoleForm key={role?.id ?? 'new-role'} schoolId={school.id} catalog={catalog} role={role} />
        {role && (members?.length ? <RoleAssignment key={JSON.stringify([role.id, memberAfter])} schoolId={school.id}
          roleId={role.id} roleLabel={role.label} subjects={members.slice(0, MEMBER_PAGE_SIZE).map(({ subject }) => subject)} />
          : <section className="panel role-assignment"><h2>Change role access</h2><p className="hint">
            {members === null ? 'The list of active members could not be loaded. Reload this page to try again.' : 'No active members are listed on this page.'}
          </p></section>)}
        {role && (memberAfter || (members && members.length > MEMBER_PAGE_SIZE)) && <nav className="workspace-tools academic-pages" aria-label="School member pages">
          {memberAfter && <Link className="button secondary" href={memberPath(role.id)} prefetch={false}>First member page</Link>}
          {members && members.length > MEMBER_PAGE_SIZE && <Link className="button secondary"
            href={memberPath(role.id, members[MEMBER_PAGE_SIZE - 1].subject)} prefetch={false}>Next member page</Link>}
        </nav>}
      </div>
    </main>
  </div>;
}

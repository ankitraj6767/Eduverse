import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound, redirect } from 'next/navigation';
import { ApiError, memberships, roles } from '../../../../lib/api';
import { sessionToken } from '../../../../lib/auth';
import { canEditRole, ROLE_MANAGE_PERMISSION, rolePermissionLabel, schoolIdSchema } from '../../../../lib/contracts';
import { EduverseMark } from '../../../mark';
import { RoleForm } from './form';
import { RoleAssignment } from './assignment';

export const metadata: Metadata = { title: 'School roles', robots: { index: false, follow: false } };

export default async function SchoolRoles({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<{ edit?: string }>;
}) {
  const id = schoolIdSchema.safeParse((await params).schoolId);
  const edit = (await searchParams).edit;
  if (!id.success || (edit !== undefined && !schoolIdSchema.safeParse(edit).success)) notFound();
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  const { school, entries } = await (async () => {
    try {
      const school = (await memberships(token)).find((item) => item.id === id.data);
      if (!school?.permissions.includes(ROLE_MANAGE_PERMISSION)) notFound();
      return { school, entries: await roles(token, school.id) };
    } catch (error) {
      if (error instanceof ApiError && error.status === 401) redirect('/workspace');
      if (error instanceof ApiError && (error.status === 403 || error.status === 404)) notFound();
      throw error;
    }
  })();
  const role = entries.find((item) => item.id === edit);
  if (edit && (!role || !canEditRole(school.permissions, role.permissions))) notFound();
  const rolesPath = '/workspace/' + school.id + '/roles';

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
                {item.permissions.map((key) => <li key={key}>{rolePermissionLabel(key)}</li>)}
              </ul> : <p className="hint">No permissions in this role.</p>}
              {!canEditRole(school.permissions, item.permissions) && <p className="hint">{item.permissions.includes(ROLE_MANAGE_PERMISSION) ?
                'Protected administrator role' : 'Requires permissions you don’t hold'}</p>}
            </div>
            {canEditRole(school.permissions, item.permissions) && <Link className="button secondary" aria-label={'Edit ' + item.label} href={rolesPath + '?' + new URLSearchParams({ edit: item.id })}>Edit</Link>}
          </li>)}</ul> : <p className="hint">No roles are listed for this school yet.</p>}
          {entries.length === 200 && <p className="hint">Showing the first 200 roles.</p>}
        </section>}
        <RoleForm key={role?.id ?? 'new-role'} schoolId={school.id} effective={school.permissions} role={role} />
        {role && <RoleAssignment key={'assignment-' + role.id} schoolId={school.id} roleId={role.id} roleLabel={role.label} />}
      </div>
    </main>
  </div>;
}

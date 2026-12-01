import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../../lib/academic-view';
import { ApiError } from '../../../../../lib/api';
import { moduleSettings } from '../../../../../lib/school-modules';
import { AUDIT_EVENTS_READ, MODULE_SETTING_AUDIT_PREFIX, auditWindowParams, defaultAuditBounds } from '../../../../../lib/school-audit-contracts';
import { schoolModuleLabel } from '../../../../../lib/school-module-contracts';
import { disabledModulePrerequisites, filterSchoolModules, moduleOverviewQuery } from '../../../../../lib/module-overview-contracts';
import { HomeworkFrame } from '../../homework/frame';
import styles from '../../homework/homework.module.css';

export const metadata: Metadata = { title: 'Check school module settings', robots: { index: false, follow: false }, referrer: 'no-referrer' };
export const dynamic = 'force-dynamic';

export default async function SchoolModuleOverview({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  if (!school.permissions.includes('schools.modules.manage')) notFound();
  const filter = moduleOverviewQuery.safeParse(await searchParams);
  const rows = filter.success ? await academicView(moduleSettings(token, school.id)).catch((error: unknown) => {
    if ((error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && error.name === 'TimeoutError')) return null;
    throw error;
  }) : null;
  const visible = filter.success && rows ? filterSchoolModules(rows, filter.data) : [];
  const blockers = disabledModulePrerequisites(rows ?? []);
  const settings = '/workspace/' + school.id + '/modules';
  const root = settings + '/overview';
  const moduleChanges = school.permissions.includes(AUDIT_EVENTS_READ)
    ? '/workspace/' + school.id + '/audit-events?' + auditWindowParams({
        ...defaultAuditBounds(new Date()), prefix: MODULE_SETTING_AUDIT_PREFIX,
      })
    : null;
  const retryQuery = new URLSearchParams();
  if (filter.data?.q !== undefined) retryQuery.set('q', filter.data.q);
  if (filter.data?.state !== undefined) retryQuery.set('state', filter.data.state);
  const retry = root + (retryQuery.size ? '?' + retryQuery : '');

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private school settings" title="Check school module settings">
    <p className="lead">Read this school’s optional module settings without changing them.</p>
    <p>Setting a module to enabled does not give anyone permission to use it. Access also depends on the account’s roles and the feature’s own requirements.</p>
    <p>These settings do not verify feature or provider availability.</p>
    <p><a className="text-link" href={settings}>Back to manage modules</a></p>
    {moduleChanges && <p><a className="text-link" href={moduleChanges}>View recorded module changes from the last 7 days</a></p>}
    <section className="panel" aria-labelledby="module-filter">
      <h2 id="module-filter">Find a module</h2>
      <form className={styles.form} aria-label="Filter module settings" action={root} method="get">
        <label>Module name or key<input name="q" type="search" autoComplete="off" maxLength={64} defaultValue={filter.data?.q} /></label>
        <label>School setting<select name="state" defaultValue={filter.data?.state ?? 'all'}>
          <option value="all">All settings</option><option value="enabled">Enabled</option><option value="disabled">Disabled</option>
        </select></label>
        <button type="submit" className="button secondary">Filter module settings</button>
        <a className="text-link" href={root}>Clear filters</a>
      </form>
      {!filter.success && <p className="alert" role="alert">Use a module name or key of up to 64 characters and choose a listed setting. No module results were requested.</p>}
    </section>
    {filter.success && rows === null && <section className="panel" aria-labelledby="module-settings-unavailable-heading">
      <h2 id="module-settings-unavailable-heading">Module settings unavailable</h2>
      <p id="module-settings-unavailable" role="alert">We couldn’t verify the current school module settings. Reload to check again.</p>
      <a className="button secondary" aria-describedby="module-settings-unavailable" href={retry}>Reload module settings</a>
    </section>}
    {rows && <section className="panel" aria-labelledby="module-results">
      <h2 id="module-results">Current school module settings</h2>
      {!rows.length ? <p>No optional modules are listed for this school.</p> : <>
        <p>Showing {visible.length} of {rows.length} module settings.</p>
        {visible.length ? <ul className="academic-list">
          {visible.map(({ key, enabled, revision }) => {
            // The API uses revision zero only when no school setting exists.
            const settingSource = revision === 0 ? 'by default' : 'by this school';
            const prerequisite = blockers.get(key);
            return <li key={key}>
              <div><h3>{schoolModuleLabel(key)}</h3><p className="hint">{key}</p></div>
              <div>
                <p>{enabled ? 'Enabled' : 'Disabled'} {settingSource}</p>
                {prerequisite && <p className="hint">Unavailable while {schoolModuleLabel(prerequisite)} is disabled.</p>}
              </div>
            </li>;
          })}
        </ul> : <p>No module settings match the selected filters.</p>}
      </>}
    </section>}
  </HomeworkFrame>;
}

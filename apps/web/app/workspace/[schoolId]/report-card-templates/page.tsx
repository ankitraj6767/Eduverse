import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { reportTemplate, reportTemplates } from '../../../../lib/report-template-api';
import { REPORT_TEMPLATE_CONFIGURE, REPORT_TEMPLATE_DRAFT, REPORT_TEMPLATE_PAGE, reportSections,
  reportTemplateQuery, reportTemplateUrl } from '../../../../lib/report-template-contracts';
import { HomeworkFrame } from '../homework/frame';
import { ReportTemplateEditor } from './form';
import styles from './templates.module.css';

const templateLinkIdentity = (label: string, version: number) =>
  JSON.stringify([label.normalize('NFC').trim().replace(/\s+/gu, ' ').toLowerCase(), version]);

export const metadata: Metadata = { title: 'Report card templates', robots: { index: false, follow: false }, referrer:'no-referrer' };

export default async function ReportCardTemplates({ params, searchParams }: {
  params: Promise<{ schoolId: string }>;
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const parsed = reportTemplateQuery.safeParse(await searchParams);
  if (!parsed.success) notFound();
  const { version, after, copy } = parsed.data;
  const { school, token } = await signedSchool((await params).schoolId);
  const canConfigure = school.permissions.includes(REPORT_TEMPLATE_CONFIGURE);
  if (!canConfigure && (copy || !school.permissions.includes(REPORT_TEMPLATE_DRAFT))) notFound();

  const template = version ? await academicView(reportTemplate(token, school.id, version, copy === '1')) : undefined;
  const catalog = !template ? await academicView(reportTemplates(token, school.id, after)) : [];
  const visible = catalog.slice(0, REPORT_TEMPLATE_PAGE);
  const last = visible.at(-1);
  const linkCounts = new Map<string, number>();
  for (const { label, version } of visible) {
    const identity = templateLinkIdentity(label, version);
    linkCounts.set(identity, (linkCounts.get(identity) ?? 0) + 1);
  }
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="School reporting" title="Report card templates">
    <p className="lead">Set the ordered headings for report cards. Templates do not contain student records or release reports.</p>
    <div className={styles.layout + (canConfigure ? ' ' + styles.columns : '')}>
      {template ? <section className={'panel ' + styles.panel} aria-labelledby="template-version-title">
        <p><Link className="text-link" href={reportTemplateUrl(school.id, after)} prefetch={false}>Back to template catalog</Link></p>
        <h2 id="template-version-title">{template.label}</h2>
        <p className="hint">Version {template.version} · <code>{template.key}</code> · Read-only</p>
        <ol className={styles.sections} aria-label="Exact saved section order">
          {template.sections.map(({ kind, heading }, index) => <li className={styles.part} key={kind}>
            <strong>{index + 1}. {heading}</strong>
            <p className="hint">{reportSections[kind]}</p>
          </li>)}
        </ol>
        {canConfigure && !copy && <p><a className="button secondary" href={reportTemplateUrl(school.id, after, template.id, true)}>Copy as a separate template</a></p>}
        {copy && <p><a className="text-link" href={reportTemplateUrl(school.id, after, template.id)}>Back to source version</a></p>}
      </section> : <section className={'panel ' + styles.panel} aria-labelledby="template-catalog-title">
        <h2 id="template-catalog-title">Latest template versions</h2>
        <p className="hint">Open a version to see its saved headings and order.</p>
        {visible.length ? <ul className={styles.sections}>{visible.map((item) => <li className={styles.part} key={item.id}>
          <strong>{item.label}</strong>
          <p className="hint">Version {item.version} · <code>{item.key}</code></p>
          <Link className="text-link" href={reportTemplateUrl(school.id, after, item.id)} prefetch={false}
            aria-label={(linkCounts.get(templateLinkIdentity(item.label, item.version)) ?? 0) > 1
              ? 'View exact version: ' + item.label + ', version ' + item.version + ', template key ' + item.key
              : 'View ' + item.label + ' version ' + item.version}>View exact version</Link>
        </li>)}</ul> : <p className="hint">No report card templates are listed on this page.</p>}
        {(after || (last && catalog.length > REPORT_TEMPLATE_PAGE)) && <nav className="pagination" aria-label="Report card template pages">
          {after && <Link className="button secondary" prefetch={false} href={reportTemplateUrl(school.id)}>First page</Link>}
          {last && catalog.length > REPORT_TEMPLATE_PAGE && <Link className="button secondary" prefetch={false}
            href={reportTemplateUrl(school.id, last.id)}>Next page</Link>}
        </nav>}
      </section>}
      {canConfigure && <ReportTemplateEditor schoolId={school.id} after={after} template={template} copying={copy === '1'}
        key={template ? template.id + (copy ? ':copy' : ':append') : 'new'} />}
    </div>
  </HomeworkFrame>;
}

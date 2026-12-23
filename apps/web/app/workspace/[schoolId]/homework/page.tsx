import type { Metadata } from 'next';
import Link from 'next/link';
import { notFound } from 'next/navigation';
import { academicClasses, academicYears, ApiError } from '../../../../lib/api';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { assignedClasses } from '../../../../lib/assigned-class-api';
import { ACADEMICS_READ, schoolIdSchema } from '../../../../lib/contracts';
import { classHomework, homeworkOptions, InvalidStaffHomeworkPage } from '../../../../lib/homework-api';
import { HOMEWORK_MANAGE, HOMEWORK_PAGE, HOMEWORK_READ, homeworkUrl } from '../../../../lib/homework-contracts';
import { reviewUrl, SUBMISSIONS_READ } from '../../../../lib/homework-review-contracts';
import { HomeworkFrame, HomeworkPager } from './frame';
import { DraftForm, PublicationForm } from './forms';
import styles from './homework.module.css';

export const metadata: Metadata = { title: 'Class homework', robots: { index: false, follow: false } };
type Query = { year?: string; class?: string; after?: string };

export default async function ClassHomeworkPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Query>;
}) {
  const { school, token } = await signedSchool((await params).schoolId);
  if (![HOMEWORK_READ, HOMEWORK_MANAGE].some((key) => school.permissions.includes(key))) notFound();
  const query = await searchParams;
  if ([query.year, query.class, query.after].some((entry) => entry !== undefined && !schoolIdSchema.safeParse(entry).success) ||
      (query.class && !query.year) || (query.after && !query.class)) notFound();
  const broad = school.permissions.includes(ACADEMICS_READ);
  const years = broad ? await academicView(academicYears(token, school.id)) : [];
  const assignments = broad ? [] : await academicView(assignedClasses(token, school.id));
  const year = years.find(({ id }) => id === query.year);
  if (broad && query.year && !year) notFound();
  if (!broad && query.year && !assignments.some(({ yearId }) => yearId === query.year)) notFound();
  const classes = year ? await academicView(academicClasses(token, school.id, year.id)) : [];
  const choices = broad ? classes.map((row) => ({ classId: row.id, yearId: row.yearId, yearLabel: year?.label ?? '', label: row.label, section: row.section })) : assignments;
  const group = choices.find(({ yearId, classId }) => yearId === query.year && classId === query.class);
  if (query.class && !group) notFound();
  const scope = group ? { schoolId: school.id, yearId: group.yearId, classId: group.classId } : null;
  const [options, records] = scope ? await academicView(Promise.all([
    homeworkOptions(token, scope),
    classHomework(token, scope, query.after).catch((error: unknown) => {
      if (error instanceof InvalidStaffHomeworkPage ||
          (error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return null;
      throw error;
    }),
  ])) : [null, []] as const;
  const mayManage = Boolean(options?.canManage && school.permissions.includes(HOMEWORK_MANAGE));
  const pageRows = records?.slice(0, HOMEWORK_PAGE) ?? [];
  const visibleRecords = mayManage ? pageRows : pageRows.filter(({ published }) => published);
  const last = pageRows.at(-1);
  const base = '/workspace/' + school.id + '/homework';
  const yearHref = (id: string) => base + '?' + new URLSearchParams({ year: id });
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} title="Class homework"
    caption={group ? group.label + ' · Section ' + group.section + ' · ' + group.yearLabel : school.displayName}>
    <p className="lead">Review class assignments. Publishing makes work visible in the linked family portal, without sending notifications. Eligible students can submit written answers for published assignments in the student workspace through the school-local due date.</p>
    {group && <p><Link className="button secondary" href={base}>Choose another class</Link></p>}
    {!group && broad && !year && <section className="panel">
      <h2>Select an academic year</h2>
      {years.length ? <ul className="academic-list">{years.map((row) => <li key={row.id}><strong>{row.label}</strong>
        <Link className="button secondary" href={yearHref(row.id)} aria-label={'Select year ' + row.label}>Select year</Link></li>)}</ul> :
        <p className="hint">No academic years are available.</p>}
    </section>}
    {!group && (!broad || year) && <section className="panel"><h2>{broad ? 'Select a class' : 'Select an assigned class'}</h2>
      {choices.length ? <ul className="academic-list">{choices.map((row) => <li key={row.yearId + ':' + row.classId}>
        <div><strong>{row.label} · {row.section}</strong><p className="hint">{row.yearLabel}</p></div>
        <Link className="button secondary" href={homeworkUrl({ schoolId: school.id, yearId: row.yearId, classId: row.classId })}
          aria-label={'Open homework for ' + row.label + ' section ' + row.section + ', ' + row.yearLabel}>Open class</Link>
      </li>)}</ul> : <p className="hint">{broad ? 'No classes are available in this year.' : 'No assigned classes are available. If you manage all classes, ask your school administrator for academic catalog access.'}</p>}
      {year && <p><Link className="text-link" href={base}>Choose another year</Link></p>}
    </section>}
    {scope && options && records === null && <section className="panel" aria-labelledby="class-homework-unavailable-heading">
      <h2 id="class-homework-unavailable-heading">Homework list unavailable</h2>
      <p id="class-homework-unavailable" role="alert">We couldn’t check the homework on this page. Reload to verify the current list.</p>
      <a className="button secondary" aria-describedby="class-homework-unavailable"
        href={homeworkUrl(scope, query.after)}>Reload this homework page</a>
    </section>}
    {scope && options && records && <div className={styles.layout + (mayManage ? ' ' + styles.columns : '')}>
      <section className={'panel ' + styles.panel} aria-labelledby="class-work">
        <h2 id="class-work">Homework for this class</h2>
        {!mayManage && <p className="hint">Your account can view published homework but cannot make changes.</p>}
        {visibleRecords.length ? <ul className={styles.items}>{visibleRecords.map((row) => <li key={row.id} className={styles.item}>
          <h3>{row.title}</h3><p className="hint">{row.subjectLabel} · Due <time dateTime={row.dueOn}>{row.dueOn}</time></p>
          <p className={styles.instructions}>{row.instructions}</p>
          {school.permissions.includes(SUBMISSIONS_READ) && <div className={styles.inlineActions}>
            <Link className="button secondary" href={reviewUrl({ ...scope, homeworkId: row.id }, undefined, undefined, query.after)} prefetch={false}
              aria-label={'Review submissions for ' + row.title}>Review submissions</Link>
          </div>}
          {mayManage && <PublicationForm scope={scope} item={{ id: row.id, title: row.title, published: row.published, revision: row.revision }} />}
        </li>)}</ul> : <p className="hint">No homework is available on this page.</p>}
        <HomeworkPager first={query.after && homeworkUrl(scope)} next={records.length > HOMEWORK_PAGE && last ? homeworkUrl(scope, last.id) : undefined} />
      </section>
      {mayManage && <DraftForm key={scope.yearId + ':' + scope.classId} scope={scope} terms={options.terms} subjects={options.subjects} />}
      {mayManage&&<p><a className="button secondary" href={'/workspace/'+scope.schoolId+'/homework/reviewed-creation?'+new URLSearchParams({year:scope.yearId,class:scope.classId})}>Review and create one homework draft</a></p>}
    </div>}
  </HomeworkFrame>;
}

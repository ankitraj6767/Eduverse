import Link from 'next/link';
import { academicView } from '../../../../lib/academic-view';
import { gradingScalePolicyReview, gradingScales } from '../../../../lib/grading-scale-api';
import { SCALE_PAGE } from '../../../../lib/grading-scale-contracts';
import { examMarksUrl, type MarkSession, type MarkViewQuery } from '../../../../lib/exam-mark-contracts';
import { GradeBands } from '../grading-scales/bands';
import { HomeworkPager } from '../homework/frame';
import { PermanentMarkPolicy } from './forms';
import { GradePolicyExample } from './example-grade';
import styles from '../exams/exam.module.css';

export async function MarkPolicySetup({ token, schoolId, exam, query }: {
  token: string; schoolId: string; exam: MarkSession; query: MarkViewQuery;
}) {
  const here = { exam: exam.id, sessionAfter: query.sessionAfter };
  const picker = { ...here, pickScale: '1' as const };
  // Once this immutable policy exists, selection URLs do not restore controls or claim they changed it.
  const unset = exam.maximumPoints === null;
  if (unset && query.pickScale) {
    const rows = await academicView(gradingScales(token, schoolId, query.scaleAfter));
    const page = rows.slice(0, SCALE_PAGE);
    const last = page.at(-1);
    return <div className={styles.form}>
      <h3>Choose an exact grading scale version</h3>
      <p className="hint">These are the latest versions in the catalog now. Choosing a row selects that exact version permanently, not future versions.</p>
      {page.length ? <ul className="academic-list">{page.map((row) => <li key={row.id}>
        <div><strong>{row.label}</strong><p className="hint">{row.key} · Version {row.version}</p></div>
        <Link className="button secondary" href={examMarksUrl(schoolId, { ...here, scale: row.id })}
          aria-label={'Preview ' + row.label + ' version ' + row.version} prefetch={false}>Preview version</Link>
      </li>)}</ul> : <p className="hint">No grading scales on this page.</p>}
      <HomeworkPager first={query.scaleAfter && examMarksUrl(schoolId, picker)} next={rows.length > SCALE_PAGE && last ?
        examMarksUrl(schoolId, { ...picker, scaleAfter: last.id }) : undefined} />
      <div className={styles.actions}>
        <Link className="button secondary" href={examMarksUrl(schoolId, here)}>Continue without a grading scale</Link>
        <Link className="text-link" href={'/workspace/' + schoolId + '/grading-scales'}>Manage grading scales</Link>
      </div>
    </div>;
  }
  const selected = unset && query.scale ? await academicView(gradingScalePolicyReview(token, schoolId, query.scale)) : null;
  const scale = selected?.scale ?? null;
  return <div className={styles.form}>
    {unset && (scale ? <>
      <h3>Selected scale: {scale.label} · Version {scale.version}</h3>
      <p className="hint">Only these exact bands will apply. If you save this policy, later versions will not replace it.</p>
      <GradeBands bands={scale.bands} />
      {selected?.completeExample && <GradePolicyExample
        key={[schoolId, exam.id, scale.id, scale.version].join(':')} bands={scale.bands} />}
      <div className={styles.actions}>
        <Link className="button secondary" href={examMarksUrl(schoolId, picker)}>Choose another grading scale</Link>
        <Link className="text-link" href={examMarksUrl(schoolId, here)}>Remove selected scale</Link>
      </div>
    </> : <div className={styles.actions}><Link className="button secondary" href={examMarksUrl(schoolId, picker)}>Choose a grading scale</Link></div>)}
    <PermanentMarkPolicy key={query.scale ?? 'no-scale'} schoolId={schoolId} exam={exam}
      scale={scale && { id: scale.id, label: scale.label, version: scale.version }} />
  </div>;
}

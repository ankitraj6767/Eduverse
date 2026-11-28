import { pointsText } from '../../../../../../../lib/personal-exam-result-contracts';
import type { ReportCardDraft } from '../../../../../../../lib/report-card-draft-contracts';
import styles from './draft.module.css';

const attendanceText = { PRESENT: 'Present', ABSENT: 'Absent', LATE: 'Late', EXCUSED: 'Excused' };

export function ReportDraftSnapshot({ draft }: { draft: ReportCardDraft }) {
  const { content } = draft;
  return <section className={'panel ' + styles.panel} aria-labelledby="draft-snapshot-heading">
    <h2 id="draft-snapshot-heading">Draft version {draft.version}</h2>
    <p>{content.studentName} · {content.classLabel} · Section {content.section}</p>
    <p className="hint">{content.termLabel} · {content.templateLabel} · Private snapshot</p>
    <div className={styles.layout}>{content.sections.map(({ kind, heading }) => <section key={kind} className={styles.item}>
      <h3>{heading}</h3>
      {kind === 'EXAM_RESULTS' && (content.exams.length ? <ul className={styles.list}>
        {content.exams.map((exam) => <li key={exam.examId} className={styles.item}>
          <strong>{exam.examTitle}</strong><p className="hint">{exam.subjectLabel} · Captured mark version {exam.markVersion}</p>
          <p>{exam.points === null ? (exam.status === 'ABSENT' ? 'Absent' : 'Exempt')
            : pointsText(exam.points) + ' out of ' + pointsText(exam.maximumPoints)}
          {exam.gradeLabel && <> · Grade: {exam.gradeLabel}</>}</p>
        </li>)}
      </ul> : <p className="hint">No released exam results were available in this snapshot.</p>)}
      {kind === 'ATTENDANCE_SUMMARY' && (content.attendance.length ? <dl className={styles.totals}>
        {content.attendance.map(({ status, recordedDays }) => <div key={status} style={{ display: 'contents' }}>
          <dt>{attendanceText[status]}</dt><dd>{recordedDays} {recordedDays === 1 ? 'recorded day' : 'recorded days'}</dd>
        </div>)}
      </dl> : <p className="hint">No attendance was recorded in this snapshot.</p>)}
      {kind === 'TEACHER_REMARKS' && <p className={styles.remark}>{content.teacherRemarks ?? 'No teacher remarks recorded.'}</p>}
      {kind === 'PRINCIPAL_REMARKS' && <p className={styles.remark}>{content.principalRemarks ?? 'No principal remarks recorded.'}</p>}
    </section>)}</div>
  </section>;
}

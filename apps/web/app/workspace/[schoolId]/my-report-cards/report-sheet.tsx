import type { FamilyReportCard } from '../../../../lib/family-report-card-contracts';
import { reportSections } from '../../../../lib/report-template-contracts';
import styles from './released-report.module.css';

const statusName = { SCORED: 'Scored', ABSENT: 'Absent', EXEMPT: 'Exempt' } as const;
const attendanceName = { PRESENT: 'Present', ABSENT: 'Absent', LATE: 'Late', EXCUSED: 'Excused' } as const;
const points = new Intl.NumberFormat('en', { useGrouping: false, maximumFractionDigits: 2 });

export function ReportSheet({ report, schoolName }: { report: FamilyReportCard; schoolName: string }) {
  return <article className={styles.sheet} aria-label="Released report card">
    <header className={styles.sheetHeader}>
      <p className="eyebrow">{schoolName} · Released version {report.version}</p>
      <h2>{report.templateLabel}</h2>
      <dl>
        <dt>Student</dt><dd>{report.studentName}</dd>
        <dt>Class</dt><dd>{report.classLabel} · Section {report.section}</dd>
        <dt>Term</dt><dd>{report.termLabel}</dd>
      </dl>
    </header>
    {report.sections.length > 1 && <nav className={styles.sectionNavigation} aria-label="Jump to a report section">
      <p><strong>Jump to a report section</strong></p>
      <ol>{report.sections.map(({ kind, heading }) => <li key={kind}>
        <a href={'#report-' + kind}>{heading === reportSections[kind] ? heading : heading + ' · ' + reportSections[kind]}</a>
      </li>)}</ol>
    </nav>}
    {report.sections.map((section) => <section className={styles.reportSection} key={section.kind} aria-labelledby={'report-' + section.kind}>
      <h3 id={'report-' + section.kind} tabIndex={-1}>{section.heading}</h3>
      {section.kind === 'EXAM_RESULTS' && (report.exams.length ? <ul className={styles.results}>
        {report.exams.map((row, index) => <li key={index}>
          <strong>{row.examTitle}</strong><p>{row.subjectLabel} · {statusName[row.status]}</p>
          {row.points !== null && <p>{points.format(row.points)} / {points.format(row.maximumPoints)} points{row.gradeLabel ? ' · Grade ' + row.gradeLabel : ''}</p>}
        </li>)}
      </ul> : <p>No released exam results were included.</p>)}
      {section.kind === 'ATTENDANCE_SUMMARY' && (report.attendance.length ? <dl className={styles.counts}>
        {report.attendance.map((row) => <div key={row.status}>
          <dt>{attendanceName[row.status]}</dt><dd>{row.recordedDays} recorded {row.recordedDays === 1 ? 'day' : 'days'}</dd>
        </div>)}
      </dl> : <p>No attendance records were included.</p>)}
      {section.kind === 'TEACHER_REMARKS' && <p className={styles.plain}>{report.teacherRemarks ?? 'No remarks were included.'}</p>}
      {section.kind === 'PRINCIPAL_REMARKS' && <p className={styles.plain}>{report.principalRemarks ?? 'No remarks were included.'}</p>}
    </section>)}
  </article>;
}

import type {CertificateDraftReview} from '../../../../../../lib/staff-certificate-contracts';
export function CertificateSnapshot({value}:{value:CertificateDraftReview}){
  return <dl>
    <dt className="hint">School</dt><dd>{value.schoolLabel}</dd>
    <dt className="hint">Student</dt><dd>{value.studentLabel}</dd>
    <dt className="hint">Academic year</dt><dd>{value.academicYearLabel}</dd>
    <dt className="hint">Class</dt><dd>{value.classLabel} · Section {value.section}</dd>
    <dt className="hint">Captured on (school local)</dt><dd><time dateTime={value.capturedOn}>{value.capturedOn}</time></dd>
  </dl>;
}

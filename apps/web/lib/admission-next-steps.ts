import type { AdmissionCaseView } from './admission-contracts';

type Outcome = AdmissionCaseView['outcome'];
type Pipeline = {
  stages: readonly {key: string; label: string; outcome: Outcome}[];
  transitions: readonly {fromStage: string; toStage: string}[];
};

export function admissionNextSteps(
  record: Pick<AdmissionCaseView, 'stageKey' | 'outcome'>,
  workflow: Pipeline,
  permissions: ReadonlySet<string>,
  hasEnrollment: boolean,
) {
  const destinations = new Set(workflow.transitions
    .filter((move) => move.fromStage === record.stageKey)
    .map((move) => move.toStage));
  // Terminal stages cannot have outgoing edges. Keep enrollment and move
  // mutually exclusive even if an inconsistent workflow projection is loaded.
  const outgoing = record.outcome === 'OPEN' ? workflow.stages.filter((stage) => destinations.has(stage.key)) : [];
  const canTransition = permissions.has('admissions.transition');
  const canDecide = permissions.has('admissions.decide');
  const stages = canTransition ? outgoing
    .filter((stage) => stage.outcome === 'OPEN' || canDecide)
    .map((stage) => ({key: stage.key, label: stage.label, terminal: stage.outcome !== 'OPEN'})) : [];
  const decisionRestricted = !canDecide && outgoing.some((stage) => stage.outcome !== 'OPEN');
  const moveStatus = outgoing.length === 0 ? 'no-moves'
    : !canTransition ? 'read-only'
    : decisionRestricted ? 'decision-restricted'
    : 'available';

  const canReadStudents = permissions.has('students.read');
  const enrollmentStatus = record.outcome !== 'ADMITTED' ? 'not-approved'
    : !canReadStudents ? 'not-visible'
    : hasEnrollment ? 'enrolled'
    : permissions.has('admissions.enroll') && permissions.has('students.create') ? 'available'
    : 'read-only';

  return {stages, moveStatus, enrollmentStatus} as const;
}

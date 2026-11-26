import 'server-only';

import { linkedChildren } from '../../../../../lib/guardian-api';
import { memberLibraryLoanUrl } from '../../../../../lib/member-library-loan-contracts';
import { ownStudent } from '../../../../../lib/student-homework-api';

export async function LibraryLoanHistoryEntry({ token, schoolId }: { token: string; schoolId: string }) {
  // This is an advisory link only; history independently checks the active tenant and exact relationship.
  const [hasOwn, hasChild] = await Promise.all([
    ownStudent(token, schoolId).then(() => true).catch(() => false),
    linkedChildren(token, schoolId, undefined, 1).then((rows) => rows.length > 0).catch(() => false),
  ]);
  if (!hasOwn && !hasChild) return null;
  return <p><a className="button secondary" href={memberLibraryLoanUrl(schoolId)}>Library loan history</a></p>;
}

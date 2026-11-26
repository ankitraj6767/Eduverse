import 'server-only';
import {notFound} from 'next/navigation';
import {academicView, signedSchool} from '../../../../lib/academic-view';
import {libraryLoanCapabilities} from '../../../../lib/library-circulation-api';
import {LIBRARY_LOANS_MANAGE, LIBRARY_LOANS_READ} from '../../../../lib/library-circulation-contracts';

export async function circulationAccess(rawSchool:string, write=false) {
  const access = await signedSchool(rawSchool);
  const manage = access.school.permissions.includes(LIBRARY_LOANS_MANAGE);
  if (!manage && (write || !access.school.permissions.includes(LIBRARY_LOANS_READ))) notFound();
  const caps = await academicView(libraryLoanCapabilities(access.token, access.school.id));
  if (!caps.canRead || (write && !caps.canIssue)) notFound();
  return {...access, canIssue:manage && caps.canIssue, schoolToday:caps.schoolToday,
    base:'/workspace/' + access.school.id + '/library-circulation'};
}

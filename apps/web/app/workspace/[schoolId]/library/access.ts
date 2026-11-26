import 'server-only';
import { notFound } from 'next/navigation';
import { memberLibraryAvailable } from '../../../../lib/member-library-api';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { LIBRARY_MANAGE, LIBRARY_READ } from '../../../../lib/staff-library-contracts';

export async function libraryAccess(rawSchool: string, write = false) {
  const access = await signedSchool(rawSchool);
  const canManage = access.school.permissions.includes(LIBRARY_MANAGE);
  if (!canManage && (write || !access.school.permissions.includes(LIBRARY_READ))) notFound();
  if (!await academicView(memberLibraryAvailable(access.token, access.school.id))) notFound();
  return {...access, canManage, base:'/workspace/' + access.school.id + '/library'};
}

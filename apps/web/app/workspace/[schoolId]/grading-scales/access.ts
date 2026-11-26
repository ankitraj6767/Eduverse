import 'server-only';
import { notFound } from 'next/navigation';
import { signedSchool } from '../../../../lib/academic-view';
import { EXAMS_MANAGE } from '../../../../lib/exam-contracts';

export async function scaleManager(schoolId: string) {
  const current = await signedSchool(schoolId);
  if (!current.school.permissions.includes(EXAMS_MANAGE)) notFound();
  return current;
}

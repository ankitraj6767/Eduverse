import 'server-only';
import { notFound, redirect } from 'next/navigation';
import { ApiError, memberships } from '../../../../lib/api';
import { sessionToken } from '../../../../lib/auth';
import { schoolIdSchema } from '../../../../lib/contracts';

export function onAdmissionError(error: unknown): never {
  if (error instanceof ApiError && error.status === 401) redirect('/workspace');
  if (error instanceof ApiError && (error.status === 403 || error.status === 404)) notFound();
  throw error;
}

export async function schoolForAdmissions(raw: string, definitionOnly = false) {
  const id = schoolIdSchema.safeParse(raw);
  if (!id.success) notFound();
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  const schools = await memberships(token).catch(onAdmissionError);
  const school = schools.find((entry) => entry.id === id.data);
  if (!school?.permissions.includes('admissions.read') &&
      !(definitionOnly && school?.permissions.includes('admissions.configure'))) notFound();
  return {token, school, url: '/workspace/' + school.id + '/admissions'};
}

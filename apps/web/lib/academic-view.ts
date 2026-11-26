import 'server-only';
import { notFound, redirect } from 'next/navigation';
import { ApiError, memberships } from './api';
import { sessionToken } from './auth';
import { schoolIdSchema } from './contracts';

export async function academicView<T>(result: Promise<T>) {
  try { return await result; }
  catch (cause) {
    if (cause instanceof ApiError && cause.status === 401) redirect('/workspace');
    if (cause instanceof ApiError && (cause.status === 403 || cause.status === 404)) notFound();
    throw cause;
  }
}
export async function signedSchool(raw: string) {
  const id = schoolIdSchema.safeParse(raw);
  if (!id.success) notFound();
  const token = await sessionToken();
  if (!token) redirect('/workspace');
  const school = (await academicView(memberships(token))).find((item) => item.id === id.data);
  if (!school) notFound();
  return { school, token };
}

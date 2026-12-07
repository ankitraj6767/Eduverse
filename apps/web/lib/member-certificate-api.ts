import 'server-only';

import { z } from 'zod';
import { ApiError, response } from './api';
import { linkedChildren } from './guardian-api';
import { CHILD_PAGE_SIZE } from './guardian-contracts';
import {
  MEMBER_CERTIFICATE_PAGE, certificateCapability, memberCertificatePage, orderedCertificatePage, privateCertificate,
  type CertificateIdentity,
} from './member-certificate-contracts';
import { ownStudent } from './student-homework-api';

const root = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/my-certificates';
const scope = (school: string, owner: CertificateIdentity) => root(school) +
  (owner.mode === 'child' ? '/children/' + z.uuid().parse(owner.child) : '');
export const exactMemberCertificatePath = (school: string, owner: CertificateIdentity, certificate: string) =>
  scope(school, owner) + '/' + z.uuid().parse(certificate);

export async function memberCertificateCapability(token: string, school: string) {
  return certificateCapability.parse(await (await response(root(school) + '/capabilities', token)).json());
}
export async function proveCertificateOwner(token: string, school: string, owner: CertificateIdentity, completeLinkedPage = false) {
  if (owner.mode === 'self') { await ownStudent(token, school); return; }
  const rows = (await linkedChildren(token, school, owner.childAfter, CHILD_PAGE_SIZE + 1,
    completeLinkedPage ? { requireCompleteResponse: true } : undefined)).slice(0, CHILD_PAGE_SIZE);
  if (!rows.some(({ studentId }) => studentId === owner.child)) throw new ApiError(404);
}
export class IncompleteMemberCertificatePage extends Error {}
export class IncompleteMemberCertificateDetail extends Error {}

function isCompleteCertificateJson(result: Response) {
  return result.status === 200 && !result.headers.has('Content-Range') &&
    result.headers.get('Content-Type')?.split(';', 1)[0]?.trim().toLowerCase() === 'application/json';
}

export async function readMemberCertificates(token: string, school: string, owner: CertificateIdentity, after?: string) {
  const query = new URLSearchParams({ limit: String(MEMBER_CERTIFICATE_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  const result = await response(scope(school, owner) + '?' + query, token);
  if (!isCompleteCertificateJson(result)) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteMemberCertificatePage();
  }
  const rows = memberCertificatePage.parse(await result.json());
  if (!orderedCertificatePage(rows, after)) throw new Error('Unexpected private certificate page');
  return rows;
}
export async function readMemberCertificate(token: string, school: string, owner: CertificateIdentity, certificate: string) {
  const result = await response(exactMemberCertificatePath(school, owner, certificate), token);
  if (!isCompleteCertificateJson(result)) {
    await result.body?.cancel().catch(() => {});
    throw new IncompleteMemberCertificateDetail();
  }
  const raw: unknown = await result.json().catch((cause: unknown) => {
    if (cause instanceof SyntaxError) throw new IncompleteMemberCertificateDetail();
    throw cause;
  });
  const parsed = privateCertificate.safeParse(raw);
  if (!parsed.success) throw new IncompleteMemberCertificateDetail();
  if (parsed.data.id !== certificate) throw new Error('Unexpected private certificate');
  return parsed.data;
}

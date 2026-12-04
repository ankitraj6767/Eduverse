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

export async function readMemberCertificates(token: string, school: string, owner: CertificateIdentity, after?: string) {
  const query = new URLSearchParams({ limit: String(MEMBER_CERTIFICATE_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  const result = await response(scope(school, owner) + '?' + query, token);
  if (result.status !== 200 || result.headers.has('Content-Range') ||
      result.headers.get('Content-Type')?.split(';', 1)[0]?.trim().toLowerCase() !== 'application/json') {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteMemberCertificatePage();
  }
  const rows = memberCertificatePage.parse(await result.json());
  if (!orderedCertificatePage(rows, after)) throw new Error('Unexpected private certificate page');
  return rows;
}
export async function readMemberCertificate(token: string, school: string, owner: CertificateIdentity, certificate: string) {
  const row = privateCertificate.parse(await (await response(exactMemberCertificatePath(school, owner, certificate), token)).json());
  if (row.id !== certificate) throw new Error('Unexpected private certificate');
  return row;
}

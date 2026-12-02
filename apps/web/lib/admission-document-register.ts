import 'server-only';
import { z } from 'zod';
import { response } from './api';
import { DOCUMENT_PAGE_SIZE, documentStatus } from './admission-document-content-contracts';
import { schoolIdSchema } from './contracts';

export const DOCUMENT_STATUS_PAGE = DOCUMENT_PAGE_SIZE;
export const ADMISSION_DOCUMENTS_MANAGE = 'admissions.documents.manage';
const canonicalUuid = schoolIdSchema.transform(value => value.toLowerCase());
const afterRevision = z.string().regex(/^(0|[1-9]\d{0,15})$/).refine(value => Number.isSafeInteger(Number(value)));
export const documentRegisterQuery = z.strictObject({
  after: canonicalUuid.optional(), caseListAfter: canonicalUuid.optional(), revisionAfter: afterRevision.optional(),
});

export type DocumentRegisterQuery = z.output<typeof documentRegisterQuery>;
export function documentRegisterPaths(school: string, caseId: string, query: DocumentRegisterQuery) {
  const casePath = '/workspace/' + schoolIdSchema.parse(school) + '/admissions/' + schoolIdSchema.parse(caseId);
  const caseContext = new URLSearchParams();
  if (query.caseListAfter) caseContext.set('caseListAfter', query.caseListAfter);
  if (query.revisionAfter !== undefined) caseContext.set('revisionAfter', query.revisionAfter);
  const documentPage = (after?: string) => {
    const page = new URLSearchParams(caseContext);
    if (after) page.set('after', canonicalUuid.parse(after));
    return casePath + '/documents' + (page.size ? '?' + page : '');
  };
  return { casePath: casePath + (caseContext.size ? '?' + caseContext : ''), documentPage };
}

export class UnverifiedAdmissionDocumentRegister extends Error {
  constructor() { super('Unverified admission document status page'); }
}

export async function admissionDocumentRegister(token: string, school: string, caseId: string, after?: string) {
  const search = new URLSearchParams({limit: String(DOCUMENT_STATUS_PAGE + 1)});
  const cursor = after ? canonicalUuid.parse(after) : undefined;
  if (cursor) search.set('after', cursor);
  const path = '/api/v1/schools/' + schoolIdSchema.parse(school) + '/admission-cases/' + schoolIdSchema.parse(caseId);
  const result = await response(path + '/documents?' + search, token);
  if (result.status !== 200 || result.headers.has('content-range')) {
    void result.body?.cancel().catch(() => {});
    throw new UnverifiedAdmissionDocumentRegister();
  }
  const rows = z.array(documentStatus).max(DOCUMENT_STATUS_PAGE + 1).safeParse(await result.json());
  if (!rows.success) throw new UnverifiedAdmissionDocumentRegister();
  // One complete bounded page, including lookahead. PostgreSQL's ascending
  // UUID order is equivalent to comparing lowercase canonical hex strings.
  let previous = cursor ?? '';
  for (const row of rows.data) {
    const current = row.id.toLowerCase();
    if (current <= previous) throw new UnverifiedAdmissionDocumentRegister();
    previous = current;
  }
  return rows.data;
}

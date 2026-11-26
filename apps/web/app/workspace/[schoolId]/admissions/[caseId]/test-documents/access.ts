import 'server-only';
import { notFound } from 'next/navigation';
import { hasSyntheticDocuments } from '../../../../../../lib/admission-document-content-api';
import { schoolIdSchema } from '../../../../../../lib/contracts';
import { onAdmissionError, schoolForAdmissions } from '../../access';

export async function syntheticCase(school: string, rawCase: string) {
  const parsed = schoolIdSchema.safeParse(rawCase);
  if (!parsed.success) notFound();
  const access = await schoolForAdmissions(school);
  if (!access.school.permissions.includes('admissions.documents.manage') ||
      !await hasSyntheticDocuments(access.token, access.school.id, parsed.data).catch(onAdmissionError)) notFound();
  const caseUrl = access.url + '/' + parsed.data;
  return { ...access, caseId: parsed.data, caseUrl, documentsUrl: caseUrl + '/test-documents' };
}

import { z } from 'zod';
import { calendarDay } from './calendar-event-contracts.ts';

const id = z.uuid().refine((value) => value === value.toLowerCase());
const text = (max: number) => z.string().trim().min(1).max(max).refine((value) => !/\p{Cc}/u.test(value));
const opaque = z.string().min(80).max(1900).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
export const MEMBER_CERTIFICATE_PAGE = 24;
export const CERTIFICATE_PDF_NAME = 'Eduverse-Bonafide-Certificate.pdf';
export const certificateCapability = z.object({ enabled: z.boolean(), pdfAvailable: z.boolean() });
export const certificateQuery = z.strictObject({ selection: opaque.optional() });
export const certificateIdentity = z.discriminatedUnion('mode', [
  z.object({ mode: z.literal('self') }),
  z.object({ mode: z.literal('child'), child: id, childAfter: id.optional() }),
]);
export const certificateSelection = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('choose-child'), after: id.optional() }),
  z.object({ kind: z.literal('list'), owner: certificateIdentity, after: id.optional() }),
  z.object({ kind: z.literal('detail'), owner: certificateIdentity, certificate: id, returnAfter: id.optional() }),
]).refine((selection) => selection.kind !== 'detail' || selection.returnAfter === undefined ||
  selection.returnAfter < selection.certificate);
export const privateCertificate = z.object({
  id, reference: z.string().regex(/^[A-Z0-9][A-Z0-9./_-]{0,39}$/), kind: z.literal('BONAFIDE'),
  schoolLabel: text(160), studentLabel: text(160), academicYearLabel: text(100), classLabel: text(100), section: text(80),
  capturedOn: calendarDay, issuedOn: calendarDay,
}).refine(({ capturedOn, issuedOn }) => capturedOn <= issuedOn);
export const memberCertificatePage = z.array(privateCertificate).max(MEMBER_CERTIFICATE_PAGE + 1);
export type CertificateSelection = z.output<typeof certificateSelection>;
export type CertificateIdentity = z.output<typeof certificateIdentity>;
export type PrivateCertificate = z.output<typeof privateCertificate>;
export function orderedCertificatePage(records: PrivateCertificate[], after?: string) {
  let previous = after;
  return records.every(({ id }) => {
    if (previous && id <= previous) return false;
    previous = id;
    return true;
  });
}
export function memberCertificateUrl(school: string, section: 'page' | 'pdf' = 'page', selection?: string) {
  const root = '/workspace/' + school + '/my-certificates' + (section === 'pdf' ? '/pdf' : '');
  return selection ? root + '?' + new URLSearchParams({ selection }) : root;
}
export function parseCertificateDownload(query: URLSearchParams) {
  const [entry, ...extra] = [...query.entries()];
  if (!entry || extra.length || entry[0] !== 'selection') return null;
  const result = opaque.safeParse(entry[1]);
  return result.success ? result.data : null;
}

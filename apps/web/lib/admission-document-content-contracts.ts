import { z } from 'zod';

export const DOCUMENT_BYTES = 10 * 1024 * 1024;
export const DOCUMENT_PAGE_SIZE = 16;
export const documentMime = z.enum(['application/pdf', 'image/png', 'image/jpeg']);
const state = z.enum(['PENDING', 'SCANNING', 'CLEAN', 'QUARANTINED']);
export const documentLabel = z.string().trim().min(1).max(100).regex(/^[^\p{Cc}\p{Cf}]+$/u);
export const documentStatus = z.object({ id: z.uuid(), label: documentLabel, state });
export const documentIntentReceipt = z.object({ id: z.uuid(), state: z.literal('PENDING') });
export const documentUploadReceipt = z.object({ id: z.uuid(), state: z.literal('SCANNING') });
export const documentGate = z.object({ enabled: z.literal(true) });
export const documentAvailability = z.object({ state, canUpload: z.boolean(), canDownload: z.boolean() })
  .refine((v) => (!v.canUpload || v.state === 'PENDING') && (!v.canDownload || v.state === 'CLEAN'));

export const documentStates = {
  PENDING: 'Pending upload', SCANNING: 'Awaiting scan verdict', CLEAN: 'Clean verdict',
  QUARANTINED: 'Quarantined',
};
const signatures = {
  'application/pdf': [37, 80, 68, 70, 45],
  'image/png': [137, 80, 78, 71, 13, 10, 26, 10],
  'image/jpeg': [255, 216, 255],
};
const extensions = { 'application/pdf': 'pdf', 'image/png': 'png', 'image/jpeg': 'jpg' };
export type DocumentMime = z.infer<typeof documentMime>;
export function matchesDocumentSignature(mime: DocumentMime, bytes: Uint8Array) {
  return signatures[mime].every((value, i) => bytes[i] === value);
}
export function documentDownloadName(mime: DocumentMime) {
  return 'Eduverse-Synthetic-Admission-Document.' + extensions[mime];
}
export const DOCUMENT_CONFIRM_HEADER = 'x-eduverse-synthetic-confirmed';

export function isDocumentRequest(headers: Headers, origin: string, upload: boolean) {
  if (headers.get('sec-fetch-site') !== 'same-origin') return false;
  if (upload) return headers.get('origin') === origin &&
    headers.get(DOCUMENT_CONFIRM_HEADER) === 'yes' &&
    headers.get('sec-fetch-mode') === 'same-origin' && headers.get('sec-fetch-dest') === 'empty';
  return headers.get('sec-fetch-mode') === 'navigate' &&
    headers.get('sec-fetch-dest') === 'document' && headers.get('sec-fetch-user') === '?1';
}

export class DocumentBodyError extends Error {
  readonly status: 400 | 413;
  constructor(status: 400 | 413) { super('Invalid synthetic document body'); this.status = status; }
}
export async function boundedDocumentBody(message: Pick<Request, 'headers' | 'body'>, max = DOCUMENT_BYTES, signal?: AbortSignal) {
  const length = message.headers.get('content-length');
  const encoding = message.headers.get('content-encoding');
  if (length !== null && (!/^\d{1,8}$/.test(length) || Number(length) > max))
    throw new DocumentBodyError(413);
  if (!message.body || length === '0' || (encoding && encoding.toLowerCase() !== 'identity'))
    throw new DocumentBodyError(400);
  signal?.throwIfAborted();
  const reader = message.body.getReader();
  const cancel = () => { void reader.cancel().catch(() => {}); };
  signal?.addEventListener('abort', cancel, { once: true });
  const chunks: Uint8Array[] = [];
  let total = 0;
  try {
    for (;;) {
      const chunk = await reader.read();
      signal?.throwIfAborted();
      if (chunk.done) break;
      total += chunk.value.byteLength;
      if (total > max) throw new DocumentBodyError(413);
      chunks.push(chunk.value);
    }
  } finally {
    signal?.removeEventListener('abort', cancel);
    void reader.cancel().catch(() => {});
    reader.releaseLock();
  }
  if (!total || (length !== null && total !== Number(length))) throw new DocumentBodyError(400);
  const bytes = new Uint8Array(total);
  let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
  return bytes;
}

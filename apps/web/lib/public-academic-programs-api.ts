import 'server-only';

import { z } from 'zod';
import { academicProgramsContent } from './academic-programs-draft-contracts';
import { response } from './api';
import { slugSchema } from './contracts';

const envelope = z.strictObject({slug:slugSchema,title:z.unknown(),blocks:z.unknown()});
// This cap accommodates a complete V116 snapshot with four-byte code points and JSON escapes.
const maxBytes = 32 * 1024;

async function readSnapshot(reply: Response): Promise<unknown> {
  const type = (reply.headers.get('content-type') ?? '').trim();
  const length = reply.headers.get('content-length');
  if (reply.status !== 200 || reply.headers.has('content-range') ||
      !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(type) ||
      reply.headers.get('cache-control')?.trim().toLowerCase() !== 'no-store' || !reply.body ||
      (length !== null && (!/^\d{1,5}$/.test(length) || Number(length) > maxBytes))) {
    void reply.body?.cancel().catch(() => {});
    throw new Error('Unverified programs response');
  }
  const reader = reply.body.getReader();
  const bytes = new Uint8Array(maxBytes);
  let written = 0;
  try {
    for (;;) {
      const {done,value} = await reader.read();
      if (done) break;
      if (value.length > maxBytes - written) {
        void reader.cancel().catch(() => {});
        throw new Error('Oversized programs response');
      }
      bytes.set(value,written);
      written += value.length;
    }
    if (length !== null && !reply.headers.has('content-encoding') && written !== Number(length))
      throw new Error('Incomplete programs response');
    return JSON.parse(new TextDecoder('utf-8',{fatal:true}).decode(bytes.subarray(0,written)));
  } finally { reader.releaseLock(); }
}

export async function publishedAcademicPrograms(rawSlug:string) {
  const slug = slugSchema.safeParse(rawSlug);
  if (!slug.success) return null;
  try {
    const path = '/api/v1/public/schools/' + encodeURIComponent(slug.data) + '/academic-programs';
    const snapshot = envelope.parse(await readSnapshot(await response(path)));
    if (snapshot.slug !== slug.data) return null;
    return academicProgramsContent.parse({title:snapshot.title,blocks:snapshot.blocks});
  } catch {
    // Fail closed; never substitute a private draft, stale response, or sample page.
    return null;
  }
}

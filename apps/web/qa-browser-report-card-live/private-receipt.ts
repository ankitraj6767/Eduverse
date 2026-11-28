import { constants } from 'node:fs';
import { lstatSync, realpathSync } from 'node:fs';
import { open } from 'node:fs/promises';
import { join } from 'node:path';

const header = 'eduverse-v104-guardian-report-v1';
const receiptName = 'guardian-browser.receipt';
const maxReceipt = 256;
const maxAgeSeconds = 90;
const ownerAudit = {
  'current-v1': 'qa_v104_admission_exam_report_continuity_audit',
  'current-v2': 'qa_admission_report_v2_audit',
} as const;
export type Version = 1 | 2;
type Phase = keyof typeof ownerAudit;
type Receipt = { password: string; version: Version };

const invalidReceipt = () => new Error('Fresh, private disposable owner-gated browser receipt required.');
const invalidWorkspace = () => new Error('Guardian browser workspace must be private, empty of prior browser output, and owned.');

export function parsePrivateReceipt(raw: string, nowSeconds: number): Receipt {
  const fields = raw.split('\n');
  const phase = fields[1];
  if (!Number.isSafeInteger(nowSeconds) || fields.length !== 7 ||
      fields[0] !== header || (phase !== 'current-v1' && phase !== 'current-v2') ||
      fields[2] !== ownerAudit[phase as Phase] || fields[3] !== 'unchanged' ||
      !/^[0-9]{10}$/.test(fields[4] ?? '') || !/^[0-9a-f]{40}$/.test(fields[5] ?? '') ||
      fields[6] !== '' || raw.length > maxReceipt) throw invalidReceipt();
  const age = nowSeconds - Number(fields[4]);
  if (age < 0 || age > maxAgeSeconds) throw invalidReceipt();
  return { version: phase === 'current-v1' ? 1 : 2, password: fields[5]! };
}

/** Validate a fresh exclusive runner directory without creating or deleting any paths. */
export function assertPrivateBrowserWorkspace(path: string): void {
  try {
    const uid = process.getuid?.();
    if (!/^\/tmp\/edu-auth-check\.[A-Za-z0-9]{6}$/.test(path) || uid === undefined || uid === 0) throw invalidWorkspace();
    const info = lstatSync(path);
    if (!info.isDirectory() || info.uid !== uid || (info.mode & 0o7777) !== 0o700 ||
        realpathSync(path) !== path) throw invalidWorkspace();
    // A dangling symlink is not absent; it can redirect a future file creation.
    for (const name of ['guardian-browser-downloads', 'guardian-browser-output']) {
      try { lstatSync(join(path, name)); }
      catch (reason) {
        if ((reason as NodeJS.ErrnoException).code === 'ENOENT') continue;
        throw reason;
      }
      throw invalidWorkspace();
    }
  } catch { throw invalidWorkspace(); }
}

/** Read one bounded file after O_NOFOLLOW and POSIX ownership/mode checks. */
export async function loadPrivateReceipt(path: string, nowSeconds: number): Promise<Receipt> {
  try {
    // Config already required this exact same owned real directory. Browser
    // output directories may now exist, so this only revalidates the parent.
    const uid = process.getuid?.();
    if (!/^\/tmp\/edu-auth-check\.[A-Za-z0-9]{6}$/.test(path) || uid === undefined || uid === 0) throw invalidReceipt();
    const parent = lstatSync(path);
    if (!parent.isDirectory() || parent.uid !== uid || (parent.mode & 0o7777) !== 0o700 ||
        realpathSync(path) !== path) throw invalidReceipt();
    const handle = await open(join(path, receiptName),
      constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
    try {
      const info = await handle.stat();
      if (!info.isFile() || info.uid !== uid || info.nlink !== 1 ||
          (info.mode & 0o7777) !== 0o600 || info.size > maxReceipt) throw invalidReceipt();
      const bytes = Buffer.alloc(maxReceipt + 1);
      try {
        const { bytesRead } = await handle.read(bytes, 0, bytes.length, 0);
        if (bytesRead !== info.size) throw invalidReceipt();
        return parsePrivateReceipt(bytes.subarray(0, bytesRead).toString('latin1'), nowSeconds);
      } finally { bytes.fill(0); }
    } finally { await handle.close(); }
  } catch { throw invalidReceipt(); }
}

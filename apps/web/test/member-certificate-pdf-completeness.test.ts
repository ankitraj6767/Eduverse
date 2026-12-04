import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { compileFunction } from 'node:vm';
import test from 'node:test';

const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const child = 'f4140406-c255-4030-832e-9e09760a5dbc';
const certificate = '5e1a54ee-304a-4129-b19e-000000000001';
const root = '/api/v1/schools/' + school + '/my-certificates';
const origin = 'http://127.0.0.1:8080';
const token = 'synthetic-member-certificate-token';

const source = (name: string) => readFileSync(new URL('../lib/' + name + '.ts', import.meta.url), 'utf8');
const data = source('report-card-pdf-contracts').replace(/^import [^\n]+\n/, '').replace(/^export /gm, '');
const shape = compileFunction(stripTypeScriptTypes(data) + '\nreturn { looksLikeReportPdf, MAX_REPORT_PDF_BYTES };', [])();

function onePagePdf() {
  const objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 160 160] >>',
  ];
  let file = '%PDF-1.4\n';
  const offsets: number[] = [];
  for (const [index, object] of objects.entries()) {
    offsets.push(file.length);
    file += (index + 1) + ' 0 obj\n' + object + '\nendobj\n';
  }
  const start = file.length;
  file += 'xref\n0 4\n0000000000 65535 f \n';
  for (const offset of offsets) file += String(offset).padStart(10, '0') + ' 00000 n \n';
  file += 'trailer\n<< /Size 4 /Root 1 0 R >>\nstartxref\n' + start + '\n%%EOF\n';
  return Buffer.from(file, 'ascii');
}
const pdf = onePagePdf();
const invoke = compileFunction(stripTypeScriptTypes(source('member-certificate-pdf-api')
  .replace(/^import [^\n]+\n/gm, '').replace('export async function', 'async function')) + '\nreturn memberCertificatePdf;',
  ['ApiError', 'exactMemberCertificatePath', 'looksLikeReportPdf', 'MAX_REPORT_PDF_BYTES', 'fetch', 'process']);

for (const audience of ['self', 'child'] as const) {
  for (const status of [206, 200]) {
    test(audience + ' certificate does not read a ranged ' + status + ' and a deliberate exact retry accepts the complete PDF', async () => {
      const owner = audience === 'self' ? { mode: 'self' } : { mode: 'child', child };
      const exact = root + (audience === 'child' ? '/children/' + child : '') + '/' + certificate;
      const seen: string[] = [];
      const headers = { 'Content-Type': 'application/pdf', 'Content-Length': String(pdf.length) };
      const ranged = new Response(pdf, { status, headers: {
        ...headers, 'cOnTeNt-RaNgE': 'bytes 0-' + (pdf.length - 1) + '/' + (pdf.length + 1),
      } });
      const complete = new Response(pdf, { status: 200, headers });
      const getReader = ranged.body!.getReader.bind(ranged.body);
      let rejectedReads = 0;
      Object.defineProperty(ranged.body, 'getReader', { value: () => {
        rejectedReads++;
        return getReader();
      } });
      const controller = new AbortController();
      const download = invoke(Error, (actualSchool: string, actualOwner: unknown, actualCert: string) => {
        assert.deepEqual([actualSchool, actualOwner, actualCert], [school, owner, certificate]);
        return exact;
      }, shape.looksLikeReportPdf, shape.MAX_REPORT_PDF_BYTES, async (url: URL, init: RequestInit) => {
        assert.equal(url.origin, origin);
        assert.equal(url.search, '');
        assert.deepEqual([init.method, init.redirect, init.cache], ['GET', 'error', 'no-store']);
        const sent = new Headers(init.headers);
        assert.deepEqual([...sent], [['accept', 'application/pdf'], ['authorization', 'Bearer ' + token]]);
        seen.push(url.pathname);
        return seen.length === 1 ? ranged : complete;
      }, { env: { EDUVERSE_API_ORIGIN: origin } });
      assert.ok(shape.looksLikeReportPdf(pdf), 'envelope, not invalid bytes, should cause rejection');
      await assert.rejects(download(token, school, owner, certificate, controller.signal), /Invalid private certificate response/);
      assert.equal(rejectedReads, 0);
      assert.deepEqual(seen, [exact + '/pdf']);
      assert.deepEqual(Buffer.from(await download(token, school, owner, certificate, controller.signal)), pdf);
      assert.deepEqual(seen, [exact + '/pdf', exact + '/pdf']);
    });
  }
}

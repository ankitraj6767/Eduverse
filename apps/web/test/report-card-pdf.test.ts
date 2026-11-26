import assert from 'node:assert/strict';
import test from 'node:test';
import { isPrivatePdfNavigation, looksLikeReportPdf, MAX_REPORT_PDF_BYTES, parseReportPdfRequest } from '../lib/report-card-pdf-contracts.ts';
const id = '266ec2d9-d684-49d8-8c9b-ab8410aff408';
const origin = 'https://school.example.test';
const payload = new TextEncoder().encode('%PDF-1.4\n1 0 obj\n<< >>\nendobj\n%%EOF\n');
test('same-origin download fetch metadata cannot be contradicted or missing', () => {
  assert.equal(isPrivatePdfNavigation(new Headers({ 'Sec-Fetch-Site': 'same-origin' }), origin), true);
  assert.equal(isPrivatePdfNavigation(new Headers({ Referer: origin + '/workspace' }), origin), true);
  assert.equal(isPrivatePdfNavigation(new Headers({}), origin), false);
  assert.equal(isPrivatePdfNavigation(new Headers({ 'Sec-Fetch-Site': 'same-site', Origin: origin }), origin), false);
  assert.equal(isPrivatePdfNavigation(new Headers({ 'Sec-Fetch-Site': 'same-origin', Origin: 'https://different.example.test' }), origin), false);
  assert.equal(isPrivatePdfNavigation(new Headers({ Referer: origin + '.wrong.example/workspace' }), origin), false);
});
test('only exact opaque release links and bounded complete PDF bytes are accepted', () => {
  const query = new URLSearchParams({ mode: 'student', report: id, version: '1' });
  assert.equal(parseReportPdfRequest(query)?.version, 1);
  assert.equal(parseReportPdfRequest(new URLSearchParams(query + '&version=2')), null);
  assert.equal(parseReportPdfRequest(new URLSearchParams(query + '&next=https://example.test')), null);
  assert.equal(parseReportPdfRequest(new URLSearchParams({ mode: 'children', report: id, version: '1' })), null);
  assert.equal(looksLikeReportPdf(payload), true);
  assert.equal(looksLikeReportPdf(payload.slice(0, -7)), false);
  assert.equal(looksLikeReportPdf(new TextEncoder().encode('<!doctype html>%%EOF')), false);
  assert.equal(looksLikeReportPdf(new Uint8Array(MAX_REPORT_PDF_BYTES + 1)), false);
});

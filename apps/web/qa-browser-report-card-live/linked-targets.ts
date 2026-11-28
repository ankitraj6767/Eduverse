import type { Version } from './private-receipt.ts';

export const guardianWeb = 'http://localhost:3000';
export const cedar = 'ab100000-0000-4000-8000-000000000001';
export const willow = 'ab100000-0000-4000-8000-000000000002';
export const sibling = 'ae010000-0000-4000-8003-000000000001';
export const guardianReports = '/workspace/' + cedar + '/my-report-cards';
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;

function invalid() { return new Error('Linked report navigation did not preserve the selected child and requested revision.'); }

function localLink(href: string | null, keys: string): URL {
  if (!href?.startsWith(guardianReports + '?')) throw invalid();
  const url = new URL(href, guardianWeb);
  if (url.origin !== guardianWeb || url.pathname !== guardianReports || url.hash ||
      [...url.searchParams.keys()].sort().join(',') !== keys ||
      url.searchParams.get('mode') !== 'children') throw invalid();
  return url;
}

export function selectedChildLink(href: string | null): { url: URL; child: string } {
  const url = localLink(href, 'child,mode');
  const child = url.searchParams.get('child');
  if (!child || !uuid.test(child) || child === sibling) throw invalid();
  return { url, child };
}

export function exactOwnedReport(href: string | null, version: Version, child: string): URL {
  const url = localLink(href, 'child,mode,report,version');
  if (!uuid.test(child) || child === sibling || url.searchParams.get('child') !== child ||
      !uuid.test(url.searchParams.get('report') ?? '') ||
      url.searchParams.get('version') !== String(version)) throw invalid();
  return url;
}

export function assertFollowedLink(target: URL, arrived: string): void {
  // Exact first-page fixture links have no continuation query or redirects.
  if (arrived !== target.href) throw invalid();
}

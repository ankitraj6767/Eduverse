import 'server-only';
import { notFound } from 'next/navigation';
import { signedSchool } from '../../../../../lib/academic-view';
import { FEES_ISSUE } from '../../../../../lib/fee-invoice-contracts';
import { FEES_READ } from '../../../../../lib/fee-plan-contracts';

export async function invoiceAccess(raw: string, requireIssue = false) {
  const { school, token } = await signedSchool(raw);
  const canIssue = school.permissions.includes(FEES_ISSUE);
  if (!school.permissions.includes(FEES_READ) || (requireIssue && !canIssue)) notFound();
  return { school, token, canIssue, base: '/workspace/' + school.id + '/fees/invoices' };
}

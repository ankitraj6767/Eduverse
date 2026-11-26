import 'server-only';
import { notFound } from 'next/navigation';
import { signedSchool } from '../../../../lib/academic-view';
import { FEES_MANAGE, FEES_READ } from '../../../../lib/fee-plan-contracts';

export async function feeAccess(id: string, requireManage = false) {
  const { school, token } = await signedSchool(id);
  const canManage = school.permissions.includes(FEES_MANAGE);
  if (!canManage && (requireManage || !school.permissions.includes(FEES_READ))) notFound();
  return { school, token, canManage, url: '/workspace/' + school.id + '/fees' };
}

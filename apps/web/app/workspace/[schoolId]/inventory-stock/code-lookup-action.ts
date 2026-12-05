'use server';

import { headers } from 'next/headers';
import { z } from 'zod';
import { memberships } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { getExactStockCodeItem, getStockCodeLookupCapability, getVerifiedStockCodeDetail } from '../../../../lib/stock-register-api';
import { stockCodeLookupInput, stockRegisterUrl } from '../../../../lib/stock-register-contracts';
import { sealStockRegister } from '../../../../lib/stock-register-ticket';

export type StockCodeLookupOutcome = { kind: 'unavailable' } | { kind: 'found'; url: string; active: boolean };
const unavailable: StockCodeLookupOutcome = { kind: 'unavailable' };

async function canRead(token: string, school: string) {
  const membership = (await memberships(token)).find(({ id }) => id === school);
  return !!membership?.permissions.includes('inventory.stock.read') &&
    (await getStockCodeLookupCapability(token, school)).canRead;
}

export async function lookupStockCode(school: string, _previous: StockCodeLookupOutcome | null, form: FormData): Promise<StockCodeLookupOutcome> {
  try {
    if ((await headers()).get('origin') !== appOrigin() || !z.uuid().safeParse(school).success) return unavailable;
    const codes = form.getAll('code');
    const code = codes.length === 1 ? stockCodeLookupInput.safeParse(codes[0]) : null;
    if (!code?.success) return unavailable;
    const token = await sessionToken();
    if (!token || !await canRead(token, school) || await sessionToken() !== token) return unavailable;
    const hit = await getExactStockCodeItem(token, school, code.data);
    if (await sessionToken() !== token) return unavailable;
    const exact = await getVerifiedStockCodeDetail(token, school, hit.id);
    if (exact.code !== code.data || exact.active !== hit.active || exact.revision !== hit.revision ||
        exact.quantity !== hit.quantity || exact.label !== hit.label || exact.unitLabel !== hit.unitLabel ||
        !await canRead(token, school) || await sessionToken() !== token) return unavailable;
    const selection = await sealStockRegister(key(), token, school, { kind: 'code-item', item: exact.id });
    return await sessionToken() === token
      ? { kind: 'found', url: stockRegisterUrl(school, selection), active: exact.active }
      : unavailable;
  } catch { return unavailable; }
}

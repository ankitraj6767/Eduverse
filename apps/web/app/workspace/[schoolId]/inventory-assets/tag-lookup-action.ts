'use server';

import { headers } from 'next/headers';
import { memberships } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { getAssetTagLookupCapabilities, getExactAssetTagHit, getVerifiedTagAssetDetail } from '../../../../lib/asset-register-api';
import { assetTagLookupInput, assetRegisterUrl } from '../../../../lib/asset-register-contracts';
import { sealAssetRegister } from '../../../../lib/asset-register-ticket';

export type AssetTagLookupOutcome = { kind: 'unavailable' } | { kind: 'found'; url: string };
const unavailable: AssetTagLookupOutcome = { kind: 'unavailable' };

async function canRead(token: string, school: string) {
  if (!(await memberships(token)).some(({ id }) => id === school)) return false;
  return (await getAssetTagLookupCapabilities(token, school)).canRead;
}

export async function lookupAssetTag(schoolId: string, _previous: AssetTagLookupOutcome | null, form: FormData): Promise<AssetTagLookupOutcome> {
  try {
    if ((await headers()).get('origin') !== appOrigin()) return unavailable;
    const tags = form.getAll('tag');
    if (tags.length !== 1) return unavailable;
    const parsed = assetTagLookupInput.safeParse({ school: schoolId, tag: tags[0] });
    if (!parsed.success) return unavailable;
    const { school, tag } = parsed.data;
    const token = await sessionToken();
    if (!token || !await canRead(token, school)) return unavailable;
    const match = await getExactAssetTagHit(token, school, tag);
    if (await sessionToken() !== token) return unavailable;
    const exact = await getVerifiedTagAssetDetail(token, school, match.categoryId, match.id);
    if (exact.tag !== tag || exact.state !== match.state || !await canRead(token, school) || await sessionToken() !== token) return unavailable;
    const selection = await sealAssetRegister(key(), token, school, { kind: 'tag-detail', category: match.categoryId, asset: match.id });
    return await sessionToken() === token ? { kind: 'found', url: assetRegisterUrl(school, selection) } : unavailable;
  } catch {
    return unavailable;
  }
}

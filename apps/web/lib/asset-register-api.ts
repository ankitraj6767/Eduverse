import 'server-only';
import { z } from 'zod';
import { response } from './api';
import {
  ASSET_PAGE, assetCapabilities, assetCategory, assetEvent, assetEventReceipt, assetRecord, assetWriteReceipt,
  assetTagLookupHit, orderedAssetEvents, orderedAssetIds, type AssetReview,
} from './asset-register-contracts';

const base = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/inventory/assets';
const categories = (school: string) => base(school) + '/categories';
const categoryPath = (school: string, category: string) => categories(school) + '/' + z.uuid().parse(category);
const items = (school: string, category: string) => categoryPath(school, category) + '/items';
const exact = (school: string, category: string, asset: string) => items(school, category) + '/' + z.uuid().parse(asset);
const page = (path: string, after?: string) => path + '?' + new URLSearchParams({
  limit: String(ASSET_PAGE + 1), ...(after !== undefined ? { after } : {}),
});
export async function getAssetCapabilities(token: string, school: string) {
  return assetCapabilities.parse(await (await response(base(school) + '/capabilities', token)).json());
}
export async function getAssetCategories(token: string, school: string, after?: string) {
  const rows = z.array(assetCategory).max(ASSET_PAGE + 1)
    .parse(await (await response(page(categories(school), after), token)).json());
  if (!orderedAssetIds(rows, after)) throw new Error('Unexpected asset categories');
  return rows;
}
export async function getCategoryAssets(token: string, school: string, category: string, after?: string) {
  const rows = z.array(assetRecord).max(ASSET_PAGE + 1)
    .parse(await (await response(page(items(school, category), after), token)).json());
  if (!orderedAssetIds(rows, after) || rows.some(({ categoryId }) => categoryId !== category)) throw new Error('Unexpected exact assets');
  return rows;
}
export async function getExactAsset(token: string, school: string, category: string, id: string) {
  const item = assetRecord.parse(await (await response(exact(school, category, id), token)).json());
  if (item.id !== id || item.categoryId !== category) throw new Error('Unexpected exact asset');
  return item;
}
function hasWholeAssetJsonEnvelope(res: Response, status = 200) {
  return res.status === status && !res.headers.has('content-range') &&
    res.headers.get('content-type')?.split(';', 1)[0]?.trim().toLowerCase() === 'application/json';
}
async function wholePrivateAssetJson(res: Response, status = 200): Promise<unknown> {
  if (!hasWholeAssetJsonEnvelope(res, status) || res.headers.get('cache-control')?.trim().toLowerCase() !== 'no-store') {
    void res.body?.cancel().catch(() => {});
    throw new Error('Private asset response could not be verified');
  }
  return res.json();
}
export async function getAssetTagLookupCapabilities(token: string, school: string) {
  return assetCapabilities.parse(await wholePrivateAssetJson(await response(base(school) + '/capabilities', token)));
}
export async function getExactAssetTagHit(token: string, school: string, tag: string) {
  return assetTagLookupHit.parse(await wholePrivateAssetJson(await response(base(school) + '/tag-lookup', token, { tag }, 'POST')));
}
export async function getVerifiedExactAsset(token: string, school: string, category: string, id: string) {
  const item = assetRecord.parse(await wholePrivateAssetJson(await response(exact(school, category, id), token)));
  if (item.id !== id || item.categoryId !== category) throw new Error('Asset lookup could not be verified');
  return item;
}
export const getVerifiedTagAssetDetail = getVerifiedExactAsset;

export async function verifyAssetStateEvent(token: string, school: string,
    review: Extract<AssetReview, { kind: 'asset-state' }>, event: string) {
  const path = exact(school, review.category, review.asset) + '/state-events?' + new URLSearchParams({
    after: String(review.expectedRevision), limit: '1',
  });
  const [row] = z.tuple([assetEvent]).parse(await wholePrivateAssetJson(await response(path, token)));
  return row.id === event && row.assetRevision === review.expectedRevision + 1
    && row.beforeState === review.verifiedFrom && row.afterState === review.state;
}

export class IncompleteAssetHistory extends Error {
  constructor() { super('Incomplete asset history response'); }
}
export async function getAssetHistory(token: string, school: string, category: string, asset: string, after = 0) {
  const res = await response(page(exact(school, category, asset) + '/state-events', String(after)), token);
  if (!hasWholeAssetJsonEnvelope(res)) {
    void res.body?.cancel().catch(() => {});
    throw new IncompleteAssetHistory();
  }
  const rows = z.array(assetEvent).max(ASSET_PAGE + 1).parse(await res.json());
  if (!orderedAssetEvents(rows, after)) throw new Error('Unexpected asset history');
  return rows;
}
export async function submitAssetReview(token: string, school: string, review: AssetReview) {
  if (review.kind === 'asset-state') {
    const res = await response(exact(school, review.category, review.asset) + '/state-events', token,
      { state: review.state, expectedRevision: review.expectedRevision, operationId: review.operationId }, 'POST');
    const knownStatus = res.status === 200 || res.status === 201;
    if (review.verifiedFrom && !knownStatus) {
      void res.body?.cancel().catch(() => {});
      throw new Error('Unexpected asset event receipt');
    }
    const json = review.verifiedFrom ? await wholePrivateAssetJson(res, res.status) : await res.json();
    const receipt = (review.verifiedFrom ? assetEventReceipt.strict() : assetEventReceipt).parse(json);
    if (!knownStatus || receipt.assetRevision !== review.expectedRevision + 1) throw new Error('Unexpected asset event receipt');
    return { reference: review.asset, revision: receipt.assetRevision, category: review.category, event: receipt.id };
  }
  const res = review.kind === 'category-new'
    ? await response(categories(school), token, { code: review.code, label: review.label }, 'POST')
    : review.kind === 'category-edit'
      ? await response(categoryPath(school, review.category), token, { label: review.label, enabled: review.enabled, expectedRevision: review.expectedRevision }, 'PUT')
      : review.kind === 'asset-new'
        ? await response(items(school, review.category), token, { tag: review.tag, label: review.label }, 'POST')
        : await response(exact(school, review.category, review.asset) + '/label', token, { label: review.label, expectedRevision: review.expectedRevision }, 'PUT');
  const receipt = assetWriteReceipt.parse(await res.json());
  if (review.kind === 'category-edit' || review.kind === 'asset-label') {
    const id = review.kind === 'category-edit' ? review.category : review.asset;
    if (res.status !== 200 || receipt.id !== id || receipt.revision !== review.expectedRevision + 1) throw new Error('Unexpected exact asset write receipt');
  } else if (res.status !== 201 || receipt.revision !== 0) throw new Error('Unexpected creation receipt');
  return { reference: receipt.id, revision: receipt.revision, category: review.kind === 'asset-label' || review.kind === 'asset-new' ? review.category : undefined, event: undefined };
}

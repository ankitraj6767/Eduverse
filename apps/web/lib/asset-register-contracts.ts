import { z } from 'zod';

const id = z.uuid().refine((value) => value === value.toLowerCase());
const label = z.string().max(120).regex(/^[^\p{Cc}]+$/u).trim().min(1);
const revision = z.number().int().min(0).max(Number.MAX_SAFE_INTEGER);
const expectedRevision = revision.max(Number.MAX_SAFE_INTEGER - 1);
const state = z.enum(['AVAILABLE', 'OUT_OF_SERVICE', 'RETIRED']);
const day = z.iso.date().refine((value) => value >= '0001-01-01' && value <= '9999-12-31');
const opaque = z.string().min(80).max(2800).regex(/^[A-Za-z0-9_-]+\.\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/);
const category = { category: id };
const asset = { ...category, asset: id };
const assetEdit = { ...asset, expectedRevision };
const categoryCode = z.string().max(32).trim().regex(/^[A-Za-z0-9][A-Za-z0-9_-]{0,31}$/).transform((value) => value.toUpperCase());
const assetTag = z.string().max(40).trim().regex(/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/).transform((value) => value.toUpperCase());
const categoryNew = { code: categoryCode, label };
const categoryEdit = { ...category, label, enabled: z.boolean(), expectedRevision };
const assetNew = { ...category, tag: assetTag, label };
const labelEdit = { ...assetEdit, label };
const stateEdit = { ...assetEdit, state };
export const ASSET_PAGE = 24;
export const assetCapabilities = z.object({ canRead: z.boolean(), canManage: z.boolean() });
export const assetCategory = z.object({ id, code: z.string().regex(/^[A-Z0-9][A-Z0-9_-]{0,31}$/), label, enabled: z.boolean(), revision });
export const assetRecord = z.object({
  id, categoryId: id, categoryLabel: label, tag: z.string().regex(/^[A-Z0-9][A-Z0-9._-]{0,39}$/),
  label, state, registeredOn: day, revision,
});
export type AssetState = z.output<typeof state>;
export function nextAssetStates(prior: AssetState): AssetState[] {
  return prior === 'AVAILABLE' ? ['OUT_OF_SERVICE'] : prior === 'OUT_OF_SERVICE' ? ['AVAILABLE', 'RETIRED'] : [];
}
export const assetEvent = z.object({
  id, assetRevision: revision.min(1), beforeState: state, afterState: state, changedOn: day, changedAt: z.iso.datetime({ offset: true }),
}).refine(({ beforeState, afterState }) => nextAssetStates(beforeState).includes(afterState));
export const assetWriteReceipt = z.object({ id, revision });
export const assetEventReceipt = z.object({ id, assetRevision: revision.min(1) });
export const assetDraft = z.discriminatedUnion('kind', [
  z.strictObject({ kind: z.literal('category-new'), ...categoryNew }),
  z.strictObject({ kind: z.literal('category-edit'), ...categoryEdit }),
  z.strictObject({ kind: z.literal('asset-new'), ...assetNew }),
  z.strictObject({ kind: z.literal('asset-label'), ...labelEdit }),
  z.strictObject({ kind: z.literal('asset-state'), ...stateEdit }),
]);
export const assetReview = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('category-new'), ...categoryNew }),
  z.object({ kind: z.literal('category-edit'), ...categoryEdit }),
  z.object({ kind: z.literal('asset-new'), ...assetNew }),
  z.object({ kind: z.literal('asset-label'), ...labelEdit }),
  z.object({ kind: z.literal('asset-state'), ...stateEdit, operationId: id, verifiedFrom: state.optional() }),
]);
// Presentation-only context from the already verified catalogue. An older
// or unusable hint must not change whether the exact detail can be read.
const catalogueReturn = z.strictObject({...category,categoryAfter:id.optional(),after:id.optional()})
  .optional().catch(undefined);
export const assetSelection = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('categories'), after: id.optional() }),
  z.object({ kind: z.literal('catalog'), ...category, categoryAfter: id.optional(), after: id.optional() }),
  z.object({ kind: z.literal('detail'), ...asset, categoryAfter: id.optional(), catalogueReturn }),
  z.strictObject({ kind: z.literal('tag-detail'), ...asset }),
  z.object({ kind: z.literal('history'), ...asset, categoryAfter: id.optional(), after: revision.optional(), catalogueReturn }),
  z.object({ kind: z.literal('manage') }),
  z.object({ kind: z.literal('category-target'), ...category, categoryAfter: id.optional(), expectedRevision }),
  z.object({ kind: z.literal('asset-target'), ...assetEdit }),
  z.object({ kind: z.literal('review'), change: assetReview }),
]);
export const assetTagLookupInput = z.strictObject({
  school: id, tag: z.string().max(40).regex(/^ *[A-Za-z0-9][A-Za-z0-9._-]* *(?![\s\S])/).pipe(assetTag),
});
export const assetTagLookupHit = z.strictObject({ id, categoryId: id, state });

export const assetQuery = z.strictObject({ selection: opaque.optional() });
export const assetPrepare = z.strictObject({ school: id, draft: assetDraft, target: opaque.optional() });
export const assetConfirm = z.strictObject({ school: id, selection: opaque, confirmed: z.literal(true) });
export type AssetChoice = z.output<typeof assetSelection>;
export type AssetDraft = z.output<typeof assetDraft>;
export type AssetReview = z.output<typeof assetReview>;
export type AssetRecord = z.output<typeof assetRecord>;
export type AssetEvent = z.output<typeof assetEvent>;
export type AssetCategory = z.output<typeof assetCategory>;

export const assetStateText: Record<AssetState, string> = { AVAILABLE: 'Available', OUT_OF_SERVICE: 'Out of service', RETIRED: 'Retired' };
export const assetDraftText = {
  'category-new': 'Create asset category', 'category-edit': 'Edit asset category', 'asset-new': 'Register a physical asset',
  'asset-label': 'Change asset label', 'asset-state': 'Change asset state',
} as const;
export function assetRegisterUrl(school: string, selection?: string) {
  const path = '/workspace/' + school + '/inventory-assets';
  return selection ? path + '?' + new URLSearchParams({ selection }) : path;
}
export function assetRevisionInput(value: string) {
  if (!/^(0|[1-9][0-9]{0,15})$/.test(value)) return undefined;
  const result = expectedRevision.safeParse(Number(value));
  return result.success ? result.data : undefined;
}
export function orderedAssetIds(rows: { id: string }[], after?: string) {
  return rows.every(({ id }) => {
    if (after && id <= after) return false;
    after = id;
    return true;
  });
}
export function orderedAssetEvents(rows: AssetEvent[], after = 0) {
  const seen = new Set<string>();
  // The first page includes the opening state transition from registration's AVAILABLE state.
  // A continuation does not know the prior event, and intervening label changes may create revision gaps.
  let lastState: AssetState | undefined = after === 0 ? 'AVAILABLE' : undefined;
  return rows.every(({ assetRevision, id, beforeState, afterState }) => {
    if (assetRevision <= after || seen.has(id) || (lastState && beforeState !== lastState)) return false;
    seen.add(id);
    after = assetRevision;
    lastState = afterState;
    return true;
  });
}

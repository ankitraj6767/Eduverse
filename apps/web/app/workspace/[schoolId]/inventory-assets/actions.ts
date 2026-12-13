'use server';

import { randomUUID } from 'node:crypto';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { getAssetCapabilities, getAssetCategories, getExactAsset, getVerifiedExactAsset, submitAssetReview, verifyAssetStateEvent } from '../../../../lib/asset-register-api';
import { ASSET_PAGE, assetConfirm, assetPrepare, assetRegisterUrl, nextAssetStates, type AssetDraft, type AssetState } from '../../../../lib/asset-register-contracts';
import { openAssetRegister, sealAssetRegister } from '../../../../lib/asset-register-ticket';

type Failure = { kind: 'denied' | 'error'; message: string };
export type AssetPrepared = Failure | { kind: 'ready'; draft: AssetDraft; selection: string };
export type AssetOutcome = Failure | { kind: 'saved'; reference: string; revision: number; url?: string; message: string };
const deny = (message: string): Failure => ({ kind: 'denied', message });
const fail = (message: string): Failure => ({ kind: 'error', message });
const unavailable = () => deny('This exact asset, category or review is not available in this school workspace.');
const sameOrigin = async () => (await headers()).get('origin') === appOrigin();
async function manager(token: string, school: string) {
  if (!(await memberships(token)).some(({ id }) => id === school)) return null;
  const result = await getAssetCapabilities(token, school);
  return result.canManage ? result : null;
}
function accessError(cause: unknown) {
  if (!(cause instanceof ApiError)) return null;
  if (cause.status === 401) return deny('Sign in again before continuing.');
  if ([403, 404].includes(cause.status)) return unavailable();
  return null;
}
export async function prepareAssetChange(value: unknown): Promise<AssetPrepared> {
  if (!await sameOrigin()) return deny('This request is not permitted.');
  const parsed = assetPrepare.safeParse(value);
  if (!parsed.success) return fail('Check the required fields, exact references and revision. Use plain text and canonical code or tag characters.');
  const { school, draft, target } = parsed.data;
  const token = await sessionToken();
  if (!token) return deny('Sign in again before continuing.');
  try {
    const capability = await manager(token, school);
    if (!capability) return unavailable();
    let verifiedFrom: AssetState | undefined;
    if (target) {
      if (!capability.canRead) return unavailable();
      const bound = await openAssetRegister(key(), target, token, school);
      if (bound?.kind === 'category-target' && (draft.kind === 'category-edit' || draft.kind === 'asset-new')) {
        if (bound.category !== draft.category || (draft.kind === 'category-edit' && bound.expectedRevision !== draft.expectedRevision)) return unavailable();
        const category = (await getAssetCategories(token, school, bound.categoryAfter)).slice(0, ASSET_PAGE)
          .find(({ id }) => id === bound.category);
        if (!category || category.revision !== bound.expectedRevision || (draft.kind === 'asset-new' && !category.enabled))
          return deny('This category changed before review. Reopen it to check current settings.');
      } else if (bound?.kind === 'asset-target' && (draft.kind === 'asset-label' || draft.kind === 'asset-state')) {
        if (bound.category !== draft.category || bound.asset !== draft.asset || bound.expectedRevision !== draft.expectedRevision) return unavailable();
        const read = draft.kind === 'asset-state' ? getVerifiedExactAsset : getExactAsset;
        const asset = await read(token, school, bound.category, bound.asset);
        if (asset.revision !== bound.expectedRevision || asset.state === 'RETIRED' ||
          (draft.kind === 'asset-state' && !nextAssetStates(asset.state).includes(draft.state)))
          return deny('This asset changed or cannot accept that update. Reopen its current record.');
        if (draft.kind === 'asset-state') verifiedFrom = asset.state;
      } else return unavailable();
    }
    const change = draft.kind === 'asset-state' ? { ...draft, operationId: randomUUID(), verifiedFrom } : draft;
    return { kind: 'ready', draft, selection: await sealAssetRegister(key(), token, school, { kind: 'review', change }) };
  } catch (cause) { return accessError(cause) ?? fail('We could not prepare a review. No change was submitted.'); }
}
const messages = {
  'category-new': 'Asset category created.', 'category-edit': 'Asset category updated.', 'asset-new': 'Physical asset registered.',
  'asset-label': 'Asset label changed.', 'asset-state': 'Asset state change recorded.',
} as const;
export async function confirmAssetChange(value: unknown): Promise<AssetOutcome> {
  if (!await sameOrigin()) return deny('This request is not permitted.');
  const parsed = assetConfirm.safeParse(value);
  if (!parsed.success) return deny('Review and confirm the exact change first.');
  const { school, selection } = parsed.data;
  const token = await sessionToken();
  if (!token) return deny('Sign in again before continuing.');
  const review = await openAssetRegister(key(), selection, token, school);
  if (review?.kind !== 'review') return unavailable();
  const { change } = review;
  try {
    const capability = await manager(token, school);
    if (!capability) return unavailable();
    if (change.kind === 'asset-state' && change.verifiedFrom && !capability.canRead) return unavailable();
    const receipt = await submitAssetReview(token, school, change);
    if (change.kind === 'asset-state' && change.verifiedFrom) {
      const unconfirmed = () => deny('The state change could not be verified in its history. Do not resubmit. Check the current record if you still have access.');
      try {
        if (!receipt.event || !await verifyAssetStateEvent(token, school, change, receipt.event)) return unconfirmed();
        const latest = await manager(token, school);
        if (!latest?.canRead) return unconfirmed();
      } catch {
        return unconfirmed();
      }
    }
    const location = capability.canRead ? await sealAssetRegister(key(), token, school, receipt.category
      ? { kind: 'detail', category: receipt.category, asset: receipt.reference } : { kind: 'categories' }) : undefined;
    return { kind: 'saved', reference: receipt.reference, revision: receipt.revision, message: messages[change.kind],
      url: location ? assetRegisterUrl(school, location) : undefined };
  } catch (cause) {
    const access = accessError(cause);
    if (access) return access;
    if (cause instanceof ApiError && cause.status === 409)
      return deny('The school could not accept this exact change. Have an authorized asset reader check for a changed revision, state, code or tag before retrying.');
    if (cause instanceof ApiError && cause.status === 400) return deny('The reviewed values were not accepted by the school.');
    return change.kind === 'asset-state'
      ? fail('We could not verify the state change. Retry the same review, not a duplicate.')
      : deny('We could not verify this change. Do not resubmit it until an authorized asset reader checks whether it took effect.');
  }
}

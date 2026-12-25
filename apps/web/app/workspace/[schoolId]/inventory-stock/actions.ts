'use server';

import { randomUUID } from 'node:crypto';
import { headers } from 'next/headers';
import { ApiError, memberships } from '../../../../lib/api';
import { appOrigin, key, sessionToken } from '../../../../lib/auth';
import { canObserveRecordedStock, canReceiveKnownStock, getStockCapability, getStockItem, getVerifiedStockCodeDetail, observeRecordedStockMovement, submitStockReview, verifyKnownStockReceipt } from '../../../../lib/stock-register-api';
import { projectStockMovement, stockConfirmation, stockRegisterUrl, stockReviewInput, type StockDraft, type StockMovementBalance } from '../../../../lib/stock-register-contracts';
import { openStockRegister, sealStockRegister } from '../../../../lib/stock-register-ticket';

type Failure = { kind: 'error' | 'denied'; message: string };
export type ReviewedStockChange = Failure | { kind: 'ready'; selection: string; draft: StockDraft; movementBalance?: StockMovementBalance };
export type StockChangeOutcome = Failure | { kind: 'uncertain'; message: string } | { kind: 'success'; message: string; item: string; revision: number; url?: string; movementUrl?: string };
export type StockMovementObservation = Failure | { kind: 'observed'; message: string };
const denied = (message: string): Failure => ({ kind: 'denied', message });
const failure = (message: string): Failure => ({ kind: 'error', message });
const unavailable = () => denied('This review or exact item is not available in your school stock register.');
const sameOrigin = async () => (await headers()).get('origin') === appOrigin();

async function manager(token: string, school: string) {
  if (!(await memberships(token)).some(({ id }) => id === school)) return null;
  const capabilities = await getStockCapability(token, school);
  return capabilities.canManage ? capabilities : null;
}
function accessDenial(cause: unknown) {
  if (!(cause instanceof ApiError)) return null;
  if (cause.status === 401) return denied('Sign in again before continuing.');
  if ([403, 404].includes(cause.status)) return unavailable();
  return null;
}
export async function prepareStockChange(raw: unknown): Promise<ReviewedStockChange> {
  if (!await sameOrigin()) return denied('This request is not permitted.');
  const parsed = stockReviewInput.safeParse(raw);
  if (!parsed.success) return failure('Enter a valid item reference and revision or the required item fields. Stock amounts must be whole units from 1 to 1,000,000.');
  const { school, draft, exact } = parsed.data;
  const token = await sessionToken();
  if (!token) return denied('Sign in again before continuing.');
  try {
    const capabilities = await manager(token, school);
    if (!capabilities) return unavailable();
    let movementBalance: StockMovementBalance | undefined;
    let knownReceiptBalance: number | undefined;
    if (exact) {
      if (!capabilities.canRead || draft.kind === 'create') return unavailable();
      const bound = await openStockRegister(key(), exact, token, school);
      if ((bound?.kind !== 'exact' && bound?.kind !== 'receive') || bound.item !== draft.item ||
          bound.expectedRevision !== draft.expectedRevision) return unavailable();
      if (bound.kind === 'receive' && (draft.kind !== 'movement' || draft.direction !== 'RECEIPT' ||
          !await canReceiveKnownStock(token, school) || await sessionToken() !== token)) return unavailable();
      const item = bound.kind === 'receive'
        ? await getVerifiedStockCodeDetail(token, school, bound.item)
        : await getStockItem(token, school, bound.item);
      if (bound.kind === 'receive') {
        if (!await canReceiveKnownStock(token, school) || await sessionToken() !== token) return unavailable();
        knownReceiptBalance = item.quantity;
      }
      if (!item.active || item.revision !== bound.expectedRevision) return denied('This item changed before review. Reopen its current details.');
      if (draft.kind === 'retire' && item.quantity !== 0) return denied('Only an active item with zero stock can be retired.');
      if (draft.kind === 'movement') {
        const projection = projectStockMovement(item, draft);
        if (!projection) return failure(draft.direction === 'USED'
          ? 'The reviewed use exceeds stock at this item revision. Enter a smaller amount.'
          : 'The reviewed receipt exceeds the stock limit at this item revision. Enter a smaller amount.');
        movementBalance = projection;
      }
    }
    const value = draft.kind === 'movement' ? { ...draft, operationId: randomUUID(), knownReceiptBalance } : draft;
    return { kind: 'ready', draft, ...(movementBalance ? { movementBalance } : {}),
      selection: await sealStockRegister(key(), token, school, { kind: 'review', value }) };
  } catch (cause) {
    return accessDenial(cause) ?? failure('We could not prepare a review. No change was submitted.');
  }
}

const successMessage = {
  create: 'Stock item created.', rename: 'Item label changed.', retire: 'Stock item retired.', movement: 'Stock movement recorded.',
} as const;
export async function confirmStockChange(raw: unknown): Promise<StockChangeOutcome> {
  if (!await sameOrigin()) return denied('This request is not permitted.');
  const parsed = stockConfirmation.safeParse(raw);
  if (!parsed.success) return denied('Review and explicitly confirm the exact change first.');
  const { school, selection } = parsed.data;
  const token = await sessionToken();
  if (!token) return denied('Sign in again before continuing.');
  const reviewed = await openStockRegister(key(), selection, token, school);
  if (reviewed?.kind !== 'review') return denied('This review expired. Verify whether it was recorded before starting another.');
  const { kind } = reviewed.value;
  const knownReceive = reviewed.value.kind === 'movement' && reviewed.value.knownReceiptBalance !== undefined;
  const unconfirmed = (): StockChangeOutcome => ({ kind: 'uncertain',
    message: 'This receipt could not be verified. Check the recorded movement. Do not resubmit this receipt.' });
  let dispatched = false;
  try {
    const capabilities = await manager(token, school);
    if (!capabilities) return unavailable();
    if (knownReceive && (reviewed.value.kind !== 'movement' || reviewed.value.direction !== 'RECEIPT' ||
        !await canReceiveKnownStock(token, school) || await sessionToken() !== token)) return unavailable();
    if (await sessionToken() !== token) return unavailable();
    dispatched = true;
    const receipt = await submitStockReview(token, school, reviewed.value);
    if (knownReceive) {
      try {
        if (reviewed.value.kind !== 'movement' || !receipt.movement ||
            !await verifyKnownStockReceipt(token, school, reviewed.value, receipt.movement) ||
            !await canReceiveKnownStock(token, school) || await sessionToken() !== token) return unconfirmed();
      } catch {
        return unconfirmed();
      }
    }
    if (await sessionToken() !== token) return unavailable();
    const url = capabilities.canRead ? stockRegisterUrl(school, await sealStockRegister(key(), token, school, { kind: 'item', item: receipt.item })) : undefined;
    const movementUrl = capabilities.canRead && reviewed.value.kind === 'movement' && receipt.movement
      ? stockRegisterUrl(school, await sealStockRegister(key(), token, school, {
        kind: 'movement-receipt', item: receipt.item, movement: receipt.movement,
        itemRevision: receipt.revision, direction: reviewed.value.direction, amount: reviewed.value.amount,
      })) : undefined;
    return { kind: 'success', item: receipt.item, revision: receipt.revision, message: successMessage[kind], url, movementUrl };
  } catch (cause) {
    const deniedByApi = accessDenial(cause);
    if (deniedByApi) return deniedByApi;
    if (cause instanceof ApiError) {
      if (cause.status === 409) return denied(kind === 'create'
        ? 'The school rejected this item code. Verify whether it already exists before trying another code.'
        : 'The school rejected this exact revision or change. Verify the current item through an authorized stock reader before attempting another change.');
      if (cause.status === 400) return denied('The school did not accept the reviewed values. Return to verify them.');
    }
    if (knownReceive) return dispatched ? unconfirmed() : unavailable();
    return kind === 'movement' && dispatched
      ? { kind: 'uncertain', message: 'We could not verify this movement. Check the recorded movement without submitting it again. Do not start a duplicate.' }
      : denied('We could not verify this change. Do not resubmit it until an authorized stock reader checks whether it took effect.');
  }
}

export async function checkRecordedStockChange(raw: unknown): Promise<StockMovementObservation> {
  if (!await sameOrigin()) return denied('This request is not permitted.');
  const parsed = stockConfirmation.safeParse(raw);
  if (!parsed.success) return unavailable();
  const { school, selection } = parsed.data;
  const token = await sessionToken();
  if (!token) return denied('Sign in again before continuing.');
  try {
    const reviewed = await openStockRegister(key(), selection, token, school);
    if (reviewed?.kind !== 'review' || reviewed.value.kind !== 'movement') return unavailable();
    if (!await canObserveRecordedStock(token, school) || await sessionToken() !== token) return unavailable();
    await observeRecordedStockMovement(token, school, reviewed.value);
    if (!await canObserveRecordedStock(token, school) || await sessionToken() !== token) return unavailable();
    return { kind: 'observed', message: 'An exact matching historical movement is recorded. This does not prove this submission caused it, the current balance, or physical stock. No movement was submitted by this check.' };
  } catch (cause) {
    return accessDenial(cause) ?? failure('No exact recorded movement could be verified. This is not proof that it was not recorded. Do not resubmit this movement.');
  }
}

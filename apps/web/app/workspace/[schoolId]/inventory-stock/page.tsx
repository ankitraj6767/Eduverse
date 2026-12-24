import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError, memberships } from '../../../../lib/api';
import { currentStockReadAuthority, readWithStockAuthority } from '../../../../lib/stock-read-authority';
import { key, sessionToken } from '../../../../lib/auth';
import { schoolStockAlertCapability } from '../../../../lib/stock-alert-api';
import { STOCK_ALERT_MANAGE, stockAlertPath } from '../../../../lib/stock-alert-contracts';
import { canReceiveKnownStock, getExactStockMovement, getStockCapability, getStockCodeLookupCapability, getStockItem, getStockItems, getStockLedger, getVerifiedStockCodeDetail, StockMovementReadUnavailable } from '../../../../lib/stock-register-api';
import { STOCK_REGISTER_PAGE, stockDirectionLabels, stockRegisterQuery, stockRegisterUrl, type StockRegisterChoice } from '../../../../lib/stock-register-contracts';
import { openStockRegister, sealStockRegister } from '../../../../lib/stock-register-ticket';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { StockWriteForm } from './write-form';
import { StockCodeLookupForm } from './code-lookup-form';
import styles from './stock-register.module.css';

export const metadata: Metadata = {
  title: 'Inventory stock register', robots: { index: false, follow: false }, referrer: 'no-referrer',
  formatDetection: { telephone: false, address: false, email: false },
};
export const dynamic = 'force-dynamic';

function movementReadUnavailable(error: unknown) {
  if (error instanceof StockMovementReadUnavailable ||
      (error instanceof ApiError && [502,503,504].includes(error.status)) ||
      (error instanceof DOMException && error.name === 'TimeoutError')) return undefined;
  throw error;
}

function ledgerItemReadUnavailable(error: unknown) {
  if ((error instanceof ApiError && (error.status === 429 || (error.status >= 500 && error.status <= 599))) ||
      (error instanceof DOMException && (error.name === 'TimeoutError' || error.name === 'AbortError')) ||
      (error instanceof TypeError && error.message === 'fetch failed' && error.cause instanceof Error)) return undefined;
  throw error;
}

export default async function StockRegisterPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = stockRegisterQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  const { selection } = query.data;
  const view = selection ? await openStockRegister(key(), selection, token, school.id) : null;
  if (selection && (!view || view.kind === 'review' || view.kind === 'exact')) notFound();
  const permissions = await academicView(getStockCapability(token, school.id));
  if (!permissions.canRead && !permissions.canManage) notFound();
  if (view?.kind === 'code-item' && !school.permissions.includes('inventory.stock.read')) notFound();
  const movement = view?.kind === 'movement-receipt' || view?.kind === 'history-movement' ? view : null;
  if ((view?.kind === 'list' || view?.kind === 'item' || view?.kind === 'code-item' || view?.kind === 'ledger' || movement) && !permissions.canRead) notFound();
  if (view?.kind === 'write' && !permissions.canManage) notFound();
  const normalRead = view?.kind === 'list' || view?.kind === 'item' || view?.kind === 'ledger' || movement !== null;
  const requireCurrentRead = async () => {
    const current = await currentStockReadAuthority(token, school.id, {
      sessionToken, memberships: () => memberships(token, { requireCompleteResponse: true }),
      capability: () => getStockCapability(token, school.id, true),
    }).catch(() => null);
    if (!current || (permissions.canManage && !current.canManage)) notFound();
    return current;
  };
  const readCurrent = <T,>(read: () => Promise<T>) => readWithStockAuthority(requireCurrentRead, read);
  const sign = (choice: StockRegisterChoice) => sealStockRegister(key(), token, school.id, choice);
  const link = async (choice: StockRegisterChoice) => stockRegisterUrl(school.id, await sign(choice));
  const root = stockRegisterUrl(school.id);
  const [listUrl, createUrl, knownUrl] = await Promise.all([
    permissions.canRead ? link({ kind: 'list' }) : null,
    permissions.canManage ? link({ kind: 'write', mode: 'create' }) : null,
    permissions.canManage ? link({ kind: 'write', mode: 'known' }) : null,
  ]);
  const items = view?.kind === 'list' ? await academicView(readCurrent(() => getStockItems(token, school.id, view.after, true))) : [];
  const item = view?.kind === 'ledger'
    ? await academicView(readCurrent(() => getStockItem(token, school.id, view.item, true).catch(ledgerItemReadUnavailable)))
    : view?.kind === 'item' ? await academicView(readCurrent(() => getStockItem(token, school.id, view.item, true))) : null;
  const codeResult = view?.kind === 'code-item' ? await (async () => {
    const read = () => getStockCodeLookupCapability(token, school.id);
    if (!(await read()).canRead || await sessionToken() !== token) return null;
    const exact = await getVerifiedStockCodeDetail(token, school.id, view.item);
    const current = await read();
    return current.canRead && await sessionToken() === token ? { exact, canManage: current.canManage } : null;
  })().catch(() => null) : null;
  const codeItem = codeResult?.exact ?? null;
  const verifyReceive = async () => await canReceiveKnownStock(token, school.id) && await sessionToken() === token;
  const codeReceive = codeItem?.active && codeItem.revision < Number.MAX_SAFE_INTEGER &&
    codeItem.quantity < 1_000_000_000 && permissions.canManage && codeResult?.canManage &&
    school.permissions.includes('inventory.stock.manage')
    ? await link({ kind: 'receive', item: codeItem.id, expectedRevision: codeItem.revision }) : null;
  const receiveItem = view?.kind === 'receive' ? await (async () => {
    if (!permissions.canRead || !permissions.canManage || !await verifyReceive()) return null;
    const exact = await getVerifiedStockCodeDetail(token, school.id, view.item);
    return exact.active && exact.revision === view.expectedRevision && await verifyReceive() ? exact : null;
  })().catch(() => null) : null;
  const shownItem = codeItem ?? item;
  const alertCutoffUrl = item && view?.kind === 'item' && school.permissions.includes(STOCK_ALERT_MANAGE)
    ? await schoolStockAlertCapability(token, school.id).then((caps) => caps.canManage
      ? stockAlertPath(school.id, item.id) + (item.active ? '' : '?view=read-only') : null).catch(() => null)
    : null;
  const ledger = item && view?.kind === 'ledger'
    ? await academicView(readCurrent(() => getStockLedger(token, school.id, item.id, view.after).catch(movementReadUnavailable))) : [];
  const recorded = movement
    ? await academicView(readCurrent(() => getExactStockMovement(token, school.id, movement).catch(movementReadUnavailable))) : null;
  const recordedBack = movement?.kind === 'history-movement'
    ? await link({ kind: 'ledger', item: movement.item, after: movement.historyAfter })
    : movement ? await link({ kind:'item', item:movement.item }) : null;
  const itemPage = items.slice(0, STOCK_REGISTER_PAGE);
  const ledgerPage = ledger?.slice(0, STOCK_REGISTER_PAGE) ?? [];
  const ledgerEntries = item && view?.kind === 'ledger' ? await Promise.all(ledgerPage.map(async row => ({
    ...row,
    url: await link({
      kind: 'history-movement', item: item.id, movement: row.id, itemRevision: row.itemRevision,
      direction: row.direction, amount: row.amount, historyAfter: view.after,
    }),
  }))) : [];
  const entries = await Promise.all(itemPage.map(async (entry) => ({ ...entry, url: await link({ kind: 'item', item: entry.id }) })));
  const [nextItems, nextLedger, detail, history, target] = await Promise.all([
    items.length > itemPage.length ? link({ kind: 'list', after: itemPage.at(-1)!.id }) : null,
    item && ledger && ledger.length > ledgerPage.length ? link({ kind: 'ledger', item: item.id, after: ledgerPage.at(-1)!.itemRevision }) : null,
    item && view?.kind === 'ledger' ? link({ kind: 'item', item: item.id }) : null,
    item ? link({ kind: 'ledger', item: item.id }) : null,
    item && view?.kind === 'item' && item.active && permissions.canManage && item.revision < Number.MAX_SAFE_INTEGER
      ? sign({ kind: 'exact', item: item.id, expectedRevision: item.revision }) : null,
  ]);

  // Link sealing and auxiliary reads can also suspend this render. Never expose
  // an earlier private result or its controls after the final authority changes.
  if (normalRead) await requireCurrentRead();

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="Inventory stock register">
    <RevalidatePrivatePage />
    <div className={styles.stock}>
      <p className="lead">Keep a record of school stock in whole units. Recording a change does not buy, sell, ship, or contact anyone.</p>
      <nav aria-label="Stock register options" className={styles.actions}>
        {view && <a href={root}>Stock register home</a>}
        {listUrl && <a className="button secondary" href={listUrl}>Browse stock items</a>}
        {createUrl && <a className="button secondary" href={createUrl}>Create stock item</a>}
        {knownUrl && <a className="button secondary" href={knownUrl}>Change a known item</a>}
      </nav>
      {!permissions.canRead && <p>Management-only access. Existing item labels, balances, and movement history are not available here.</p>}
      {!view && permissions.canRead && <StockCodeLookupForm key={school.id} school={school.id} />}
      {view?.kind === 'code-item' && !codeItem && <section className="panel">
        <p role="alert">Could not verify this exact stock item. No record was shown.</p>
      </section>}
      {view?.kind === 'receive' && (receiveItem && selection ? <section className="panel" aria-labelledby="stock-receive">
        <h2 id="stock-receive">Record received units</h2>
        <p>{receiveItem.label} · Units: {receiveItem.unitLabel}</p>
        <p>Use this only for units already physically received. It does not place an order or record a payment.</p>
        <StockWriteForm key={selection} school={school.id} mode="receive"
          target={{ item: receiveItem.id, revision: receiveItem.revision, retirementAvailable: false, selection }} />
      </section> : <p role="alert">This exact item cannot be reviewed for receipt. Find the current item again before recording any change.</p>)}
      {view?.kind === 'write' && <section className="panel" aria-labelledby="stock-write">
        <h2 id="stock-write">{view.mode === 'create' ? 'New stock item' : 'Change a known stock item'}</h2>
        <StockWriteForm key={selection} school={school.id} mode={view.mode} />
      </section>}
      {view?.kind === 'list' && <section className="panel" aria-labelledby="stock-items">
        <h2 id="stock-items">Stock items</h2>
        {entries.length ? <ul className="academic-list">{entries.map(({ url, code, label, unitLabel, quantity, active }) =>
          <li key={url}><div><a href={url}>{label} ({code})</a><p>{quantity} {unitLabel} · {active ? 'Active' : 'Retired'}</p></div></li>)}</ul>
          : <p>No items are available on this page.</p>}
        {(view.after || nextItems) && <nav aria-label="Stock item pages" className="pagination">
          {view.after && listUrl && <a href={listUrl}>First page</a>}
          {nextItems && <a href={nextItems}>Next page</a>}
        </nav>}
      </section>}
      {shownItem && (view?.kind === 'item' || view?.kind === 'code-item') && <section className="panel" aria-labelledby="stock-item">
        <h2 id="stock-item">Stock item details</h2>
        <dl><dt>Label</dt><dd>{shownItem.label}</dd><dt>Code</dt><dd>{shownItem.code}</dd><dt>Unit</dt><dd>{shownItem.unitLabel}</dd>
          <dt>Balance</dt><dd>{shownItem.quantity} {shownItem.unitLabel}</dd><dt>Status</dt><dd>{shownItem.active ? 'Active' : 'Retired'}</dd>
          <dt>Item reference</dt><dd><code>{shownItem.id}</code></dd><dt>Current revision</dt><dd>{shownItem.revision}</dd></dl>
        {alertCutoffUrl && <p><a className="button secondary" href={alertCutoffUrl}>
          {shownItem.active ? 'Configure low-stock cutoff' : 'View retired item cutoff'}
        </a></p>}
        {codeReceive && <p><a className="button secondary" href={codeReceive}>Record received units</a></p>}
        {history && <p><a className="button secondary" href={history}>View movement history</a></p>}
        {target && item && <StockWriteForm key={selection} school={school.id} mode="known"
          target={{ item: item.id, revision: item.revision, retirementAvailable: item.quantity === 0, selection: target }} />}
      </section>}
      {movement && <section className="panel" aria-labelledby="recorded-stock-movement">
        <h2 id="recorded-stock-movement">Exact recorded stock movement</h2>
        {recorded ? <>
          <dl>
            <dt>Movement</dt><dd>{stockDirectionLabels[recorded.direction]} · {recorded.amount} whole units</dd>
            <dt>School-local date</dt><dd><time dateTime={recorded.movedOn}>{recorded.movedOn}</time></dd>
            <dt>Balance at this movement</dt><dd>{recorded.previousQuantity} → {recorded.resultingQuantity}</dd>
            <dt>Recorded revision</dt><dd>{recorded.itemRevision}</dd>
          </dl>
          <p>These are the balances at this recorded movement, not current stock.</p>
        </> : recorded === undefined ? <p role="alert">The exact recorded movement could not be checked.{movement.kind === 'movement-receipt' ? ' No change was resent.' : ''}</p>
          : <p role="status">{movement.kind === 'movement-receipt' ? 'The confirmed movement was not found in this exact read.' : 'The selected movement was not found in this exact read.'} This does not mean it was never recorded.</p>}
        {recorded === undefined && <p><a href={stockRegisterUrl(school.id, selection)}>Recheck this exact movement</a></p>}
        {recordedBack && <p><a href={recordedBack}>{movement.kind === 'history-movement' ? 'Back to movement history' : 'Open current item'}</a></p>}
      </section>}
      {view?.kind === 'ledger' && item === undefined && <section className="panel" aria-labelledby="unavailable-stock-ledger">
        <h2 id="unavailable-stock-ledger">Movement history</h2>
        <p role="alert">This movement history page could not be verified. No movements are shown.</p>
        <p><a href={stockRegisterUrl(school.id, selection)}>Check this history page again</a></p>
      </section>}
      {item && view?.kind === 'ledger' && <section className="panel" aria-labelledby="stock-ledger">
        <h2 id="stock-ledger">Movement history</h2>
        <p>{item.label} ({item.code})</p>
        {detail && <p><a href={detail}>Back to item details</a></p>}
        {selection&&school.permissions.includes('inventory.stock.read')&&<p><a className="button secondary" href={root+'/movement-summary?'+new URLSearchParams({selection})}>Recorded historical movement summary</a></p>}
        {ledger === undefined ? <>
          <p role="alert">This movement history page could not be verified. No movements are shown.</p>
          <p><a href={stockRegisterUrl(school.id, selection)}>Check this history page again</a></p>
        </> : ledgerEntries.length ? <ol className={styles.ledger}>{ledgerEntries.map(({ itemRevision, direction, amount, previousQuantity, resultingQuantity, movedOn, url }) =>
          <li key={itemRevision}><strong>{stockDirectionLabels[direction]} · {amount} {item.unitLabel}</strong>
            <p>School-local date: <time dateTime={movedOn}>{movedOn}</time></p>
            <p>Balance: {previousQuantity} → {resultingQuantity} · Revision {itemRevision}</p>
            <a href={url} aria-label={'Check recorded movement, revision ' + itemRevision}>Check recorded movement</a></li>)}</ol>
          : <p>No movements are available on this page.</p>}
        {ledger && (view.after || nextLedger) && <nav aria-label="Stock movement pages" className="pagination">
          {view.after && history && <a href={history}>First page</a>}
          {nextLedger && <a href={nextLedger}>Next page</a>}
        </nav>}
      </section>}
    </div>
  </HomeworkFrame>;
}

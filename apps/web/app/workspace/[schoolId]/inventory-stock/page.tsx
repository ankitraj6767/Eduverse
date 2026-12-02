import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { key } from '../../../../lib/auth';
import { schoolStockAlertCapability } from '../../../../lib/stock-alert-api';
import { STOCK_ALERT_MANAGE, stockAlertPath } from '../../../../lib/stock-alert-contracts';
import { getExactStockMovement, getStockCapability, getStockItem, getStockItems, getStockLedger, StockMovementReadUnavailable } from '../../../../lib/stock-register-api';
import { STOCK_REGISTER_PAGE, stockDirectionLabels, stockRegisterQuery, stockRegisterUrl, type StockRegisterChoice } from '../../../../lib/stock-register-contracts';
import { openStockRegister, sealStockRegister } from '../../../../lib/stock-register-ticket';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { StockWriteForm } from './write-form';
import styles from './stock-register.module.css';

export const metadata: Metadata = {
  title: 'Inventory stock register', robots: { index: false, follow: false }, referrer: 'no-referrer',
  formatDetection: { telephone: false, address: false, email: false },
};
export const dynamic = 'force-dynamic';

export default async function StockRegisterPage({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = stockRegisterQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  const permissions = await academicView(getStockCapability(token, school.id));
  if (!permissions.canRead && !permissions.canManage) notFound();
  const { selection } = query.data;
  const view = selection ? await openStockRegister(key(), selection, token, school.id) : null;
  if (selection && (!view || view.kind === 'review' || view.kind === 'exact')) notFound();
  if ((view?.kind === 'list' || view?.kind === 'item' || view?.kind === 'ledger' || view?.kind === 'movement-receipt') && !permissions.canRead) notFound();
  if (view?.kind === 'write' && !permissions.canManage) notFound();
  const sign = (choice: StockRegisterChoice) => sealStockRegister(key(), token, school.id, choice);
  const link = async (choice: StockRegisterChoice) => stockRegisterUrl(school.id, await sign(choice));
  const root = stockRegisterUrl(school.id);
  const [listUrl, createUrl, knownUrl] = await Promise.all([
    permissions.canRead ? link({ kind: 'list' }) : null,
    permissions.canManage ? link({ kind: 'write', mode: 'create' }) : null,
    permissions.canManage ? link({ kind: 'write', mode: 'known' }) : null,
  ]);
  const items = view?.kind === 'list' ? await academicView(getStockItems(token, school.id, view.after)) : [];
  const item = view?.kind === 'item' || view?.kind === 'ledger' ? await academicView(getStockItem(token, school.id, view.item)) : null;
  const alertCutoffUrl = item && view?.kind === 'item' && school.permissions.includes(STOCK_ALERT_MANAGE)
    ? await schoolStockAlertCapability(token, school.id).then((caps) => caps.canManage
      ? stockAlertPath(school.id, item.id) + (item.active ? '' : '?view=read-only') : null).catch(() => null)
    : null;
  const ledger = item && view?.kind === 'ledger' ? await academicView(getStockLedger(token, school.id, item.id, view.after)) : [];
  const recorded = view?.kind === 'movement-receipt'
    ? await academicView(getExactStockMovement(token, school.id, view).catch((error: unknown) => {
      if (error instanceof StockMovementReadUnavailable ||
          (error instanceof ApiError && [502,503,504].includes(error.status)) ||
          (error instanceof DOMException && error.name === 'TimeoutError')) return undefined;
      throw error;
    })) : null;
  const recordedBack = view?.kind === 'movement-receipt' ? await link({ kind:'item', item:view.item }) : null;
  const itemPage = items.slice(0, STOCK_REGISTER_PAGE);
  const ledgerPage = ledger.slice(0, STOCK_REGISTER_PAGE);
  const entries = await Promise.all(itemPage.map(async (entry) => ({ ...entry, url: await link({ kind: 'item', item: entry.id }) })));
  const [nextItems, nextLedger, detail, history, target] = await Promise.all([
    items.length > itemPage.length ? link({ kind: 'list', after: itemPage.at(-1)!.id }) : null,
    item && ledger.length > ledgerPage.length ? link({ kind: 'ledger', item: item.id, after: ledgerPage.at(-1)!.itemRevision }) : null,
    item && view?.kind === 'ledger' ? link({ kind: 'item', item: item.id }) : null,
    item ? link({ kind: 'ledger', item: item.id }) : null,
    item && view?.kind === 'item' && item.active && permissions.canManage && item.revision < Number.MAX_SAFE_INTEGER
      ? sign({ kind: 'exact', item: item.id, expectedRevision: item.revision }) : null,
  ]);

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
      {item && view?.kind === 'item' && <section className="panel" aria-labelledby="stock-item">
        <h2 id="stock-item">Stock item details</h2>
        <dl><dt>Label</dt><dd>{item.label}</dd><dt>Code</dt><dd>{item.code}</dd><dt>Unit</dt><dd>{item.unitLabel}</dd>
          <dt>Balance</dt><dd>{item.quantity} {item.unitLabel}</dd><dt>Status</dt><dd>{item.active ? 'Active' : 'Retired'}</dd>
          <dt>Item reference</dt><dd><code>{item.id}</code></dd><dt>Current revision</dt><dd>{item.revision}</dd></dl>
        {alertCutoffUrl && <p><a className="button secondary" href={alertCutoffUrl}>
          {item.active ? 'Configure low-stock cutoff' : 'View retired item cutoff'}
        </a></p>}
        {history && <p><a className="button secondary" href={history}>View movement history</a></p>}
        {target && <StockWriteForm key={selection} school={school.id} mode="known"
          target={{ item: item.id, revision: item.revision, retirementAvailable: item.quantity === 0, selection: target }} />}
      </section>}
      {view?.kind === 'movement-receipt' && <section className="panel" aria-labelledby="recorded-stock-movement">
        <h2 id="recorded-stock-movement">Exact recorded stock movement</h2>
        {recorded ? <>
          <dl>
            <dt>Movement</dt><dd>{stockDirectionLabels[recorded.direction]} · {recorded.amount} whole units</dd>
            <dt>School-local date</dt><dd><time dateTime={recorded.movedOn}>{recorded.movedOn}</time></dd>
            <dt>Balance at this movement</dt><dd>{recorded.previousQuantity} → {recorded.resultingQuantity}</dd>
            <dt>Recorded revision</dt><dd>{recorded.itemRevision}</dd>
          </dl>
          <p>These are the balances at this recorded movement, not current stock.</p>
        </> : recorded === undefined ? <p role="alert">The exact recorded movement could not be checked. No change was resent.</p>
          : <p role="status">The confirmed movement was not found in this exact read. This does not mean it was never recorded.</p>}
        {recorded === undefined && <p><a href={stockRegisterUrl(school.id, selection)}>Recheck this exact movement</a></p>}
        {recordedBack && <p><a href={recordedBack}>Open current item</a></p>}
      </section>}
      {item && view?.kind === 'ledger' && <section className="panel" aria-labelledby="stock-ledger">
        <h2 id="stock-ledger">Movement history</h2>
        <p>{item.label} ({item.code})</p>
        {detail && <p><a href={detail}>Back to item details</a></p>}
        {ledgerPage.length ? <ol className={styles.ledger}>{ledgerPage.map(({ itemRevision, direction, amount, previousQuantity, resultingQuantity, movedOn }) =>
          <li key={itemRevision}><strong>{stockDirectionLabels[direction]} · {amount} {item.unitLabel}</strong>
            <p>School-local date: <time dateTime={movedOn}>{movedOn}</time></p>
            <p>Balance: {previousQuantity} → {resultingQuantity} · Revision {itemRevision}</p></li>)}</ol>
          : <p>No movements are available on this page.</p>}
        {(view.after || nextLedger) && <nav aria-label="Stock movement pages" className="pagination">
          {view.after && history && <a href={history}>First page</a>}
          {nextLedger && <a href={nextLedger}>Next page</a>}
        </nav>}
      </section>}
    </div>
  </HomeworkFrame>;
}

import type { Metadata } from 'next';
import { notFound } from 'next/navigation';
import { academicView, signedSchool } from '../../../../lib/academic-view';
import { ApiError } from '../../../../lib/api';
import { key } from '../../../../lib/auth';
import { getAssetCapabilities, getAssetTagLookupCapabilities, getAssetCategories, getAssetHistory, getCategoryAssets, getExactAsset, getVerifiedTagAssetDetail, IncompleteAssetHistory } from '../../../../lib/asset-register-api';
import { ASSET_PAGE, assetQuery, assetRegisterUrl, assetStateText, type AssetChoice } from '../../../../lib/asset-register-contracts';
import { openAssetRegister, sealAssetRegister } from '../../../../lib/asset-register-ticket';
import { HomeworkFrame } from '../homework/frame';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';
import { AssetManageForm } from './manage-form';
import { AssetTagLookupForm } from './tag-lookup-form';
import styles from './assets.module.css';

export const metadata: Metadata = {
  title: 'Physical asset register', robots: { index: false, follow: false }, referrer: 'no-referrer',
  formatDetection: { telephone: false, address: false, email: false },
};
export const dynamic = 'force-dynamic';

export default async function InventoryAssets({ params, searchParams }: {
  params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = assetQuery.safeParse(await searchParams);
  if (!query.success) notFound();
  const { school, token } = await signedSchool((await params).schoolId);
  const capability = await academicView(getAssetCapabilities(token, school.id));
  if (!capability.canRead && !capability.canManage) notFound();
  const { selection } = query.data;
  const selected = selection ? await openAssetRegister(key(), selection, token, school.id) : null;
  if (selection && (!selected || ['review', 'category-target', 'asset-target'].includes(selected.kind))) notFound();
  const viaTagLookup = selected?.kind === 'tag-detail';
  const view = selected?.kind === 'tag-detail'
    ? { kind: 'detail' as const, category: selected.category, asset: selected.asset, categoryAfter: undefined, catalogueReturn: undefined }
    : selected;
  if (view && (view.kind === 'manage' ? !capability.canManage : !capability.canRead)) notFound();
  const sign = (choice: AssetChoice) => sealAssetRegister(key(), token, school.id, choice);
  const link = async (choice: AssetChoice) => assetRegisterUrl(school.id, await sign(choice));
  const root = assetRegisterUrl(school.id);
  const [categoriesUrl, manageUrl] = await Promise.all([
    capability.canRead ? link({ kind: 'categories' }) : null,
    capability.canManage ? link({ kind: 'manage' }) : null,
  ]);

  const categories = view?.kind === 'categories' ? await academicView(getAssetCategories(token, school.id, view.after)) : [];
  const category = view?.kind === 'catalog'
    ? (await academicView(getAssetCategories(token, school.id, view.categoryAfter))).slice(0, ASSET_PAGE).find(({ id }) => id === view.category)
    : undefined;
  if (view?.kind === 'catalog' && !category) notFound();
  const items = view?.kind === 'catalog' && category ? await academicView(getCategoryAssets(token, school.id, category.id, view.after)) : [];
  let exact: Awaited<ReturnType<typeof getExactAsset>> | null = null;
  if (view?.kind === 'detail' || view?.kind === 'history') {
    try {
      if (viaTagLookup && !(await getAssetTagLookupCapabilities(token, school.id)).canRead)
        throw new Error('Asset lookup access could not be verified');
      const load = viaTagLookup ? getVerifiedTagAssetDetail : getExactAsset;
      exact = await academicView(load(token, school.id, view.category, view.asset));
      if (viaTagLookup && !(await getAssetTagLookupCapabilities(token, school.id)).canRead)
        throw new Error('Asset lookup access could not be verified');
    } catch (error: unknown) {
      if (viaTagLookup) return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="Physical asset register">
        <RevalidatePrivatePage />
        <section className="panel">
          <h2>Asset details unavailable</h2>
          <p role="alert">Could not verify this exact asset.</p>
          <p><a href={root}>Return to the asset register</a></p>
        </section>
      </HomeworkFrame>;
      const temporary = (error instanceof ApiError && [502, 503, 504].includes(error.status)) ||
        (error instanceof DOMException && error.name === 'TimeoutError');
      if (!temporary || view.kind !== 'detail' || capability.canManage || !selection) throw error;
      // Keep the exact session-bound selection, but render no unverified asset details.
      return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="Physical asset register">
        <RevalidatePrivatePage />
        <section className="panel">
          <h2>Asset details unavailable</h2>
          <p role="alert">Could not check this asset right now.</p>
          <p><a href={assetRegisterUrl(school.id, selection)}>Retry this exact asset</a></p>
        </section>
      </HomeworkFrame>;
    }
  }
  const historyPage = exact && view?.kind === 'history' ?
    await academicView(getAssetHistory(token, school.id, exact.categoryId, exact.id, view.after)).catch((error: unknown) => {
      if (error instanceof IncompleteAssetHistory) return null;
      throw error;
    }) : [];
  const events = historyPage ?? [];
  const categoryPage = categories.slice(0, ASSET_PAGE);
  const itemPage = items.slice(0, ASSET_PAGE);
  // A state transition and its resulting exact revision are recorded together.
  // A rename can skip a history revision, and a later read can see a newer event.
  const historyUnverified = historyPage === null || exact !== null && events.some(({ assetRevision, afterState }) =>
    assetRevision === exact.revision && afterState !== exact.state);
  const eventPage = events.slice(0, ASSET_PAGE);
  const categoryLinks = view?.kind === 'categories' ? await Promise.all(categoryPage.map(async (item) => ({
    ...item, url: await link({ kind: 'catalog', category: item.id, categoryAfter: view.after }),
  }))) : [];
  const itemLinks = view?.kind === 'catalog' ? await Promise.all(itemPage.map(async (item) => ({
    ...item, url: await link({ kind: 'detail', category: item.categoryId, asset: item.id, categoryAfter: view.categoryAfter,
      catalogueReturn: { category: view.category, categoryAfter: view.categoryAfter, after: view.after } }),
  }))) : [];
  const origin = view?.kind === 'detail' || view?.kind === 'history' ? view.catalogueReturn : undefined;
  // Forward only the already sealed catalogue anchors that still belong to this exact asset.
  const catalogueReturn = exact && origin && origin.category === exact.categoryId &&
      (!origin.categoryAfter || origin.categoryAfter < exact.categoryId) && (!origin.after || origin.after < exact.id)
    ? origin : undefined;
  const [nextCategory, nextItem, firstItem, nextHistory, firstHistory, currentAsset, categoryTarget, assetTarget] = await Promise.all([
    categories.length > categoryPage.length ? link({ kind: 'categories', after: categoryPage.at(-1)!.id }) : null,
    view?.kind === 'catalog' && items.length > itemPage.length ? link({ ...view, after: itemPage.at(-1)!.id }) : null,
    view?.kind === 'catalog' && view.after ? link({ ...view, after: undefined }) : null,
    view?.kind === 'history' && !historyUnverified && events.length > eventPage.length ? link({ ...view, after: eventPage.at(-1)!.assetRevision, catalogueReturn }) : null,
    view?.kind === 'history' && !historyUnverified && view.after ? link({ ...view, after: undefined, catalogueReturn }) : null,
    view?.kind === 'history' ? link({ kind: 'detail', category: view.category, asset: view.asset, categoryAfter: view.categoryAfter, catalogueReturn }) : null,
    capability.canManage && view?.kind === 'catalog' && category && category.revision < Number.MAX_SAFE_INTEGER
      ? sign({ kind: 'category-target', category: category.id, categoryAfter: view.categoryAfter, expectedRevision: category.revision }) : null,
    !viaTagLookup && capability.canManage && exact && view?.kind === 'detail' && exact.state !== 'RETIRED' && exact.revision < Number.MAX_SAFE_INTEGER
      ? sign({ kind: 'asset-target', asset: exact.id, category: exact.categoryId, expectedRevision: exact.revision }) : null,
  ]);
  const historyUrl = view?.kind === 'detail' && exact
    ? await link({ kind: 'history', category: exact.categoryId, asset: exact.id, categoryAfter: view.categoryAfter, catalogueReturn }) : null;

  const catalogueBack = view?.kind === 'detail' && catalogueReturn
    ? await link({ kind: 'catalog', ...catalogueReturn }) : null;

  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff workspace" title="Physical asset register">
    <RevalidatePrivatePage />
    <div className={styles.assets}>
      <p className="lead">Track individual school assets and their service states. No purchasing, assignments, disposal, or notifications are triggered.</p>
      <nav aria-label="Asset register options" className={styles.actions}>
        {view && <a href={root}>Asset register home</a>}
        {categoriesUrl && <a className="button secondary" href={categoriesUrl}>Browse asset categories</a>}
        {manageUrl && <a className="button secondary" href={manageUrl}>Manage asset records</a>}
      </nav>
      {!capability.canRead && <p>Management-only access. Existing labels, categories, catalogue, and history are not available here.</p>}
      {!view && capability.canRead && <AssetTagLookupForm key={school.id} school={school.id} />}
      {view?.kind === 'manage' && <section className="panel" aria-labelledby="asset-manage">
        <h2 id="asset-manage">Manage the asset register</h2>
        <AssetManageForm key={selection} school={school.id} />
      </section>}
      {view?.kind === 'categories' && <section className="panel" aria-labelledby="asset-category-list">
        <h2 id="asset-category-list">Asset categories</h2>
        {categoryLinks.length ? <ul className="academic-list">{categoryLinks.map(({ url, label, code, enabled }) =>
          <li key={url}><div><a href={url}>{label} ({code})</a><p>{enabled ? 'Registration enabled' : 'Registration disabled'}</p></div></li>)}</ul>
          : <p>No categories are listed on this page.</p>}
        {(view.after || nextCategory) && <nav className="pagination" aria-label="Asset category pages">
          {view.after && categoriesUrl && <a href={categoriesUrl}>First page</a>}{nextCategory && <a href={nextCategory}>Next page</a>}
        </nav>}
      </section>}
      {view?.kind === 'catalog' && category && <section className="panel" aria-labelledby="exact-catalogue">
        <h2 id="exact-catalogue">Assets in this category</h2>
        <dl><dt>Category</dt><dd>{category.label} ({category.code})</dd><dt>Category reference</dt><dd><code>{category.id}</code></dd>
          <dt>Revision</dt><dd>{category.revision}</dd><dt>New registrations</dt><dd>{category.enabled ? 'Enabled' : 'Disabled'}</dd></dl>
        {itemLinks.length ? <ul className="academic-list">{itemLinks.map(({ url, tag, label, state }) =>
          <li key={url}><div><a href={url}>{label} ({tag})</a><p>{assetStateText[state]}</p></div></li>)}</ul>
          : <p>No assets are listed on this page.</p>}
        {(firstItem || nextItem) && <nav className="pagination" aria-label="Asset catalogue pages">
          {firstItem && <a href={firstItem}>First page</a>}{nextItem && <a href={nextItem}>Next page</a>}
        </nav>}
        {categoryTarget && <AssetManageForm key={selection} school={school.id}
          target={{ kind: 'category', category: category.id, revision: category.revision, enabled: category.enabled, selection: categoryTarget }} />}
      </section>}
      {view?.kind === 'detail' && exact && <section className="panel" aria-labelledby="asset-detail">
        <h2 id="asset-detail">Asset details</h2>
        <dl><dt>Asset</dt><dd>{exact.label} ({exact.tag})</dd><dt>Category at registration</dt><dd>{exact.categoryLabel}</dd>
          <dt>State</dt><dd>{assetStateText[exact.state]}</dd>
          <dt>Registered on (school-local)</dt><dd><time dateTime={exact.registeredOn}>{exact.registeredOn}</time></dd>
          <dt>Category reference</dt><dd><code>{exact.categoryId}</code></dd><dt>Asset reference</dt><dd><code>{exact.id}</code></dd>
          <dt>Revision</dt><dd>{exact.revision}</dd></dl>
        {catalogueBack && <p><a href={catalogueBack}>Back to this asset catalogue page</a></p>}
        {historyUrl && <p><a className="button secondary" href={historyUrl}>View state history</a></p>}
        {assetTarget && <AssetManageForm key={selection} school={school.id} target={{ kind: 'asset', category: exact.categoryId, asset: exact.id,
          revision: exact.revision, state: exact.state, selection: assetTarget }} />}
      </section>}
      {view?.kind === 'history' && exact && <section className="panel" aria-labelledby="asset-history">
        <h2 id="asset-history">Asset state history</h2>
        <p>{exact.label} ({exact.tag})</p>
        {currentAsset && <p><a href={currentAsset}>Back to asset details</a></p>}
        {historyUnverified ? <>
          <p role="status">Could not verify this exact asset history page. No state changes are shown.</p>
          {selection && <p><a className="button secondary" href={assetRegisterUrl(school.id, selection)}>Recheck this exact history page</a></p>}
        </> : eventPage.length ? <ol className={styles.history}>{eventPage.map(({ assetRevision, beforeState, afterState, changedOn }) =>
          <li key={assetRevision}><strong>{assetStateText[beforeState]} to {assetStateText[afterState]}</strong>
            <p>School-local date: <time dateTime={changedOn}>{changedOn}</time> · Revision {assetRevision}</p></li>)}</ol>
          : <p>No state changes are listed on this page.</p>}
        {(firstHistory || nextHistory) && <nav className="pagination" aria-label="Asset history pages">
          {firstHistory && <a href={firstHistory}>First page</a>}{nextHistory && <a href={nextHistory}>Next page</a>}
        </nav>}
      </section>}
    </div>
  </HomeworkFrame>;
}

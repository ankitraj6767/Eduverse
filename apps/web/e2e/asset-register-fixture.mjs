// TEST ONLY: private synthetic asset records; never imported by the deployed web project.
const categoryId = (index) => '25909dee-69e3-4a74-8111-' + String(index).padStart(12, '0');
const assetId = (index) => '55ac7e20-f66b-4629-9a8e-' + String(index).padStart(12, '0');
const eventId = (index) => '911faf90-4458-47d1-8e98-' + String(index).padStart(12, '0');
const schoolDay = '2026-11-27';
const changedAt = '2026-11-26T21:00:00Z';
export function createAssetRegisterFixture({ school, accessToken }) {
  const calls = [];
  let mode = null, categories = [], assets = [], history = new Map(), operations = new Map();
  const tracePath = '/health/asset-register';
  async function health(request, read, json) {
    if (request.method === 'GET') return json(200, calls);
    if (request.method !== 'POST') return json(405, {});
    const input = JSON.parse(await read(request));
    if (![null, 'off', 'read', 'manage', 'both', 'tag', 'tag-partial'].includes(input.mode)) return json(400, {});
    mode = input.mode;
    if (input.reset) {
      calls.length = 0;
      categories = Array.from({ length: 25 }, (_, i) => ({
        id: categoryId(i + 1), code: 'CAT-' + (i + 1), label: 'Synthetic category ' + (i + 1), enabled: i < 24, revision: 0,
      }));
      assets = [{ id: assetId(1), categoryId: categoryId(1), categoryLabel: 'Frozen synthetic label',
        tag: 'TAG-1', label: 'Synthetic asset 1', registeredOn: schoolDay, state: 'OUT_OF_SERVICE', revision: 50 }];
      if (mode === 'tag' || mode === 'tag-partial') assets.push({
        id: assetId(25), categoryId: categoryId(25), categoryLabel: 'Frozen neighboring category',
        tag: 'TAG-10', label: 'Synthetic neighboring asset', registeredOn: schoolDay, state: 'AVAILABLE', revision: 0,
      });
      history = new Map([[assetId(1), Array.from({ length: 25 }, (_, i) => ({
        id: eventId(i + 1), assetRevision: (i + 1) * 2, beforeState: i % 2 ? 'OUT_OF_SERVICE' : 'AVAILABLE',
        afterState: i % 2 ? 'AVAILABLE' : 'OUT_OF_SERVICE', changedOn: schoolDay, changedAt, actor: 'fixture-asset-actor-private',
      }))]]);
      operations = new Map();
    }
    return json(200, { mode });
  }
  async function api(path, request, read, json, response) {
    const route = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/inventory\/assets\/(capabilities|categories|tag-lookup)(?:\/([0-9a-f-]+)(?:\/(items)(?:\/([0-9a-f-]+)(?:\/(label|state-events))?)?)?)?$/);
    if (!route || route[1] !== school || mode === null) return false;
    const [, , part, category, items, asset, action] = route;
    const tagMode = mode === 'tag' || mode === 'tag-partial';
    const done = (status, data = {}) => { json(status, data); return true; };
    const privateResult = (status, data, partial = false) => {
      response.writeHead(status, {
        'Content-Type': 'application/json', 'Cache-Control': 'no-store',
        ...(partial ? { 'Content-Range': 'bytes 0-1/10' } : {}),
      });
      response.end(data === undefined ? undefined : JSON.stringify(data));
      return true;
    };
    if (request.headers.authorization !== 'Bearer ' + accessToken() || mode === 'off') return done(403);
    const canRead = mode === 'read' || mode === 'both' || tagMode, canManage = mode === 'manage' || mode === 'both';
    if (part === 'capabilities') {
      if (request.method !== 'GET') return done(405);
      return tagMode ? privateResult(200, { canRead, canManage }) : done(200, { canRead, canManage });
    }
    if (part === 'tag-lookup') {
      if (!tagMode || !canRead) return done(403);
      if (request.method !== 'POST' || category || path.search !== '' ||
          request.headers['content-type'] !== 'application/json') return done(405);
      let input;
      try { input = JSON.parse(await read(request)); } catch { return done(400); }
      if (!input || Object.keys(input).length !== 1 || typeof input.tag !== 'string' ||
          !/^[A-Z0-9][A-Z0-9._-]{0,39}$/.test(input.tag)) return done(400);
      const match = assets.find(({ tag }) => tag === input.tag);
      calls.push({ action: 'tag-lookup', matched: Boolean(match) });
      if (!match) return privateResult(404);
      const { id, categoryId, state } = match;
      const partial = mode === 'tag-partial';
      return privateResult(partial ? 206 : 200, { id, categoryId, state }, partial);
    }
    const selectedCategory = categories.find(({ id }) => id === category);
    const selectedAsset = assets.find(({ id, categoryId }) => id === asset && categoryId === category);
    if (request.method === 'GET') {
      calls.push({ action: action === 'state-events' ? 'history' : asset ? 'detail' : items ? 'catalog' : 'categories' });
      if (!canRead) return done(403);
      const after = path.searchParams.get('after') ?? '', limit = Number(path.searchParams.get('limit') ?? '30');
      if (!category) return done(200, categories.filter(({ id }) => id > after).slice(0, limit));
      if (!items || !selectedCategory) return done(404);
      if (!asset) return done(200, assets.filter(({ id, categoryId }) => categoryId === category && id > after).slice(0, limit));
      if (!selectedAsset) return done(404);
      if (!action) return tagMode ? privateResult(200, selectedAsset) : done(200, selectedAsset);
      if (action === 'state-events') return done(200, (history.get(asset) ?? []).filter(({ assetRevision }) => assetRevision > Number(after)).slice(0, limit));
      return done(404);
    }
    if (!canManage) return done(403);
    const input = JSON.parse(await read(request));
    const receipt = (item) => ({ id: item.id, revision: item.revision, label: 'fixture-asset-private-extra' });
    if (!category && request.method === 'POST') {
      calls.push({ action: 'create-category', input });
      if (categories.some(({ code }) => code === input.code)) return done(409);
      const item = { id: categoryId(26), ...input, enabled: true, revision: 0 };
      categories.push(item);
      return done(201, receipt(item));
    }
    if (!selectedCategory) return done(404);
    if (!items && request.method === 'PUT') {
      calls.push({ action: 'edit-category', input });
      if (selectedCategory.revision !== input.expectedRevision || typeof input.enabled !== 'boolean') return done(409);
      Object.assign(selectedCategory, { label: input.label, enabled: input.enabled, revision: selectedCategory.revision + 1 });
      return done(200, receipt(selectedCategory));
    }
    if (items && !asset && request.method === 'POST') {
      calls.push({ action: 'register', input });
      if (!selectedCategory.enabled) return done(404);
      if (assets.some(({ tag }) => tag === input.tag)) return done(409);
      const item = { id: assetId(2), ...input, categoryId: category, categoryLabel: selectedCategory.label, revision: 0,
        registeredOn: schoolDay, state: 'AVAILABLE' };
      assets.push(item);
      return done(201, receipt(item));
    }
    if (!selectedAsset) return done(404);
    if (action === 'label' && request.method === 'PUT') {
      calls.push({ action: 'rename', input });
      if (selectedAsset.state === 'RETIRED' || selectedAsset.revision !== input.expectedRevision) return done(409);
      Object.assign(selectedAsset, { label: input.label, revision: selectedAsset.revision + 1 });
      return done(200, receipt(selectedAsset));
    }
    if (action === 'state-events' && request.method === 'POST') {
      calls.push({ action: 'state', input });
      const prior = operations.get(input.operationId);
      if (prior) return prior.asset === asset && JSON.stringify(prior.input) === JSON.stringify(input) ? done(200, prior.receipt) : done(409);
      const previous = selectedAsset.state;
      const allowed = previous === 'AVAILABLE' ? ['OUT_OF_SERVICE'] : previous === 'OUT_OF_SERVICE' ? ['AVAILABLE', 'RETIRED'] : [];
      if (selectedAsset.revision !== input.expectedRevision || !allowed.includes(input.state)) return done(409);
      Object.assign(selectedAsset, { state: input.state, revision: selectedAsset.revision + 1 });
      const item = { id: eventId(25 + selectedAsset.revision), assetRevision: selectedAsset.revision,
        beforeState: previous, afterState: input.state, changedOn: schoolDay, changedAt };
      history.set(asset, [...(history.get(asset) ?? []), item]);
      const output = { id: item.id, assetRevision: item.assetRevision, state: 'fixture-asset-private-extra' };
      operations.set(input.operationId, { asset, input, receipt: output });
      return done(input.state === 'OUT_OF_SERVICE' ? 503 : 201, output);
    }
    return done(405);
  }
  return { tracePath, health, api };
}

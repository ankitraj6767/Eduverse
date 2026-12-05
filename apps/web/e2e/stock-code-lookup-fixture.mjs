// Test-only, synthetic tenant. Never delegates stock reads to a production API.
export const stockCodeSchool = 'd01278db-387b-4129-bd91-0d4b405fadd2';
const controlPath = '/health/stock-code-lookup';
const basePath = '/api/v1/schools/' + stockCodeSchool + '/inventory/stock/';
const items = Object.freeze([
  Object.freeze({ id: '0ee03ad7-5f73-4224-92ee-55acf43c989d', code: 'BOX-KIT.01', label: 'Synthetic workshop kit',
    unitLabel: 'boxes', quantity: 7, active: true, revision: 4 }),
  Object.freeze({ id: 'bf02c56f-9b5e-415a-8c7e-fae2b337ae34', code: 'TRAY-RET.02', label: 'Synthetic retired tray',
    unitLabel: 'trays', quantity: 0, active: false, revision: 2 }),
]);

export function createStockCodeLookupFixture(accessToken) {
  let mode = null;
  const calls = [];
  const canRead = () => mode === 'both';
  function memberships() {
    return mode ? [{
      id: stockCodeSchool, slug: 'synthetic-stock-code-lookup', displayName: 'Synthetic Stock Code School',
      permissions: [...(canRead() ? ['inventory.stock.read'] : []), 'inventory.stock.manage'],
    }] : [];
  }
  async function route(path, request, response, read, json) {
    const method = request.method;
    if (path.pathname === controlPath) {
      if (method === 'GET') json(200, { items, calls });
      else if (method !== 'POST') json(405, {});
      else {
        const { mode: next, reset } = JSON.parse(await read(request));
        if (![null, 'both', 'manage'].includes(next)) json(400, {});
        else { mode = next; if (reset) calls.length = 0; json(200, { mode }); }
      }
      return true;
    }
    if (!path.pathname.startsWith(basePath)) return false;
    const resource = path.pathname.slice(basePath.length);
    const call = { method, resource, query: path.search };
    calls.push(call);
    response.setHeader('Cache-Control', 'no-store');
    const out = (status, body) => { json(status, body); return true; };
    if (request.headers.authorization !== 'Bearer ' + accessToken() || !mode) return out(403, {});
    if (resource === 'capabilities' && method === 'GET') return out(200, { canRead: canRead(), canManage: true });
    if (!canRead()) return out(403, {});
    if (resource === 'code-lookup' && method === 'POST' && !path.search) {
      if (request.headers['content-type'] !== 'application/json') return out(415, {});
      const body = JSON.parse(await read(request));
      if (!body || Object.keys(body).length !== 1 || typeof body.code !== 'string') return out(400, {});
      call.code = body.code;
      const row = items.find(({ code }) => code === body.code);
      return row ? out(200, row) : out(404, {});
    }
    if (method === 'GET' && !path.search) {
      const row = items.find(({ id }) => resource === 'items/' + id);
      if (row) return out(200, row);
    }
    // Any unexpected list, movement or write request stays visible in the trace.
    return out(405, {});
  }
  return { memberships, route };
}

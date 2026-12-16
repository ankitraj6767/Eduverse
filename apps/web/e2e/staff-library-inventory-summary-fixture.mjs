// TEST ONLY: isolated staff Library summary control and exact synthetic SSR trace.
const control = '/health/staff-library-inventory-summary';
const exact = /^\/api\/v1\/schools\/([0-9a-f-]+)\/library\/inventory-summary$/;
const modes = [null, 'whole', 'zero', 'partial', 'ranged', 'revoked', 'catalogue', 'catalogue-mismatch'];
const catalogue = /^\/api\/v1\/schools\/([0-9a-f-]+)\/library\/books$/;
const testTitle = (last, title, state) => ({
  id: '7bf9be80-e236-4a25-8422-' + String(last).padStart(12, '0'),
  title, state, revision: 0, author: null, isbn: null, activeCopies: 0,
});
const catalogueRows = [
  testTitle(1, 'Synthetic published record', 'PUBLISHED'),
  ...Array.from({ length: 25 }, (_, index) => testTitle(index + 2,
    'Synthetic draft ' + String(index + 1).padStart(2, '0'), 'DRAFT')),
  testTitle(27, 'Synthetic archived record', 'ARCHIVED'),
];
const whole = { draftTitles: 105, publishedTitles: 0, archivedTitles: 1, activeCopies: 2, retiredCopies: 3 };
const zero = { draftTitles: 0, publishedTitles: 0, archivedTitles: 0, activeCopies: 0, retiredCopies: 0 };

export function createStaffLibraryInventorySummaryFixture({ school, staffToken }) {
  let mode = null;
  const trace = [];
  return {
    async route({ path, request, response, read, json }) {
      if (path.pathname === control) {
        if (request.method === 'GET') { json(200, trace); return true; }
        if (request.method !== 'POST') { json(405, {}); return true; }
        let input;
        try { input = JSON.parse(await read(request)); } catch { json(400, {}); return true; }
        if (!input || !modes.includes(input.mode)) { json(400, {}); return true; }
        mode = input.mode;
        trace.length = 0;
        json(200, { mode });
        return true;
      }
      if (mode === null) return false;
      const inventory = catalogue.exec(path.pathname);
      if ((mode === 'catalogue' || mode === 'catalogue-mismatch') && inventory) {
        const { searchParams } = path;
        const state = searchParams.get('state');
        const search = searchParams.get('search') || '';
        const after = searchParams.get('after') || '';
        const limit = searchParams.get('limit');
        if (request.method !== 'GET' || inventory[1] !== school || request.headers.authorization !== 'Bearer ' + staffToken) {
          json(403, {}); return true;
        }
        if (limit !== '25' || (state && !['DRAFT', 'PUBLISHED', 'ARCHIVED'].includes(state))) {
          json(400, {}); return true;
        }
        trace.push({ catalogue: true, state, search, after, method: request.method });
        response.setHeader('Cache-Control', 'no-store');
        const rows = mode === 'catalogue-mismatch' ? [catalogueRows[0]] : catalogueRows.filter(row =>
          (!state || row.state === state) && row.id > after && row.title.toLowerCase().startsWith(search.toLowerCase())).slice(0, Number(limit));
        json(200, rows);
        return true;
      }
      const selected = exact.exec(path.pathname);
      if (!selected) return false;
      const hasQuery = path.search !== '';
      const staff = request.headers.authorization === 'Bearer ' + staffToken;
      const record = { school: selected[1], method: request.method, hasQuery, staff };
      if (request.method !== 'GET' || hasQuery || selected[1] !== school || !staff || mode === 'revoked') {
        const status = request.method !== 'GET' ? 405 : hasQuery ? 400 : 403;
        trace.push({ ...record, status });
        response.writeHead(status, { 'Cache-Control': 'no-store' });
        response.end();
        return true;
      }

      const body = JSON.stringify(mode === 'zero' ? zero : (mode === 'catalogue' || mode === 'catalogue-mismatch')
        ? { draftTitles: 25, publishedTitles: 1, archivedTitles: 1, activeCopies: 0, retiredCopies: 0 } : whole);
      const length = Buffer.byteLength(body);
      const status = mode === 'partial' ? 206 : 200;
      const headers = { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'Content-Length': length };
      if (mode === 'partial' || mode === 'ranged') headers['Content-Range'] = 'bytes 0-' + (length - 1) + '/' + (length + 40);
      trace.push({ ...record, status });
      response.writeHead(status, headers);
      response.end(body);
      return true;
    },
  };
}

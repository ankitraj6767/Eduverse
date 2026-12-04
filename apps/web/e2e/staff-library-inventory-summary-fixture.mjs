// TEST ONLY: isolated staff Library summary control and exact synthetic SSR trace.
const control = '/health/staff-library-inventory-summary';
const exact = /^\/api\/v1\/schools\/([0-9a-f-]+)\/library\/inventory-summary$/;
const modes = [null, 'whole', 'zero', 'partial', 'ranged', 'revoked'];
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

      const body = JSON.stringify(mode === 'zero' ? zero : whole);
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

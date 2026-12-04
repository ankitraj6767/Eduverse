// TEST ONLY: low-privilege, exact, opt-in regular teacher timetable fixtures.
const control = '/health/own-regular-timetable';
const pathPattern = /^\/api\/v1\/schools\/([0-9a-f-]+)\/academic-years\/([0-9a-f-]+)\/classes\/([0-9a-f-]+)\/terms\/([0-9a-f-]+)\/my-regular-timetable$/;
const modes = [null, 'whole', 'empty', 'partial', 'ranged', 'mismatched', 'revoked'];
export function createOwnRegularTimetableFixture({ schoolId, yearId, classId, term, staffToken }) {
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
      const parts = pathPattern.exec(path.pathname);
      if (!parts) return false;
      const [, school, year, cls, termId] = parts;
      const isStaff = request.headers.authorization === 'Bearer ' + staffToken;
      const row = { school, year, cls, termId, method: request.method, hasQuery: path.search !== '', isStaff };
      const denied = request.method !== 'GET' ? 405 : row.hasQuery ? 400 :
        !isStaff || school !== schoolId || year !== yearId || cls !== classId || mode === 'revoked' ? 403 : termId !== term.id ? 404 : 0;
      if (denied) {
        trace.push({ ...row, status: denied });
        response.writeHead(denied, { 'Cache-Control': 'no-store' });
        response.end();
        return true;
      }
      const status = mode === 'partial' ? 206 : 200;
      const body = JSON.stringify({
        schoolId, yearId, classId, termId: mode === 'mismatched' ? 'ff1269f9-97cf-44b7-8f31-95bb57648a4f' : term.id,
        termStartsOn: term.startsOn, termEndsOn: term.endsOn,
        periods: mode === 'empty' ? [] : [{
          id: '406ea8fd-d434-4b51-ab54-4b8e234a2d30', subjectCode: 'OWN',
          subjectLabel: 'Own recurring mathematics', weekday: 3, startsAt: '09:15', endsAt: '10:00',
        }],
      });
      const length = Buffer.byteLength(body);
      const headers = { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'Content-Length': length };
      if (mode === 'partial' || mode === 'ranged') headers['Content-Range'] = 'bytes 0-' + (length - 1) + '/' + (length + 40);
      trace.push({ ...row, status });
      response.writeHead(status, headers);
      response.end(body);
      return true;
    },
  };
}

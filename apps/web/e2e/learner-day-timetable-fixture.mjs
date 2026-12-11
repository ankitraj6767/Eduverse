// TEST ONLY: exact synthetic day/result failures; no live credentials or records.
const controls = '/health/learner-day-timetable';
const scopePath = /^\/api\/v1\/schools\/([0-9a-f-]+)\/(my-student|my-timetable\/day)$/;
const ownHomeworkPath = /^\/api\/v1\/schools\/([0-9a-f-]+)\/my-student-homework$/;
const modes = [null, 'whole', 'partial', 'ranged', 'wrong-date', 'no-private-cache', 'revoked', '404', 'homework-outage', 'homework-due'];
const selected = '2028-02-29';
const empty = '2028-03-04';
export function createLearnerDayTimetableFixture() {
  let mode = null, trace = [], revoked = false;
  return {
    observe(path, request) {
      if (mode === null || !path.pathname.startsWith('/api/v1/') || scopePath.test(path.pathname)) return;
      if (request.method !== 'GET' || /timetable|attendance|class-agenda/.test(path.pathname))
        trace.push({ unexpected: path.pathname, method: request.method });
    },
    async route({ path, request, response, read, json, school, student }) {
      if (path.pathname === controls) {
        if (request.method === 'GET') { json(200, trace); return true; }
        if (request.method !== 'POST') { json(405, {}); return true; }
        let input;
        try { input = JSON.parse(await read(request)); } catch { json(400, {}); return true; }
        if (!input || !modes.includes(input.mode)) { json(400, {}); return true; }
        mode = input.mode;
        revoked = false;
        if (!input.keepTrace || mode === null) trace = [];
        json(200, { mode }); return true;
      }
      const homework = ownHomeworkPath.exec(path.pathname);
      if (mode === 'homework-due' && homework?.[1] === school && student && request.method === 'GET') {
        trace.push({ schoolId: school, endpoint: 'my-student-homework', on: null, method: 'GET', status: 200 });
        json(200, [{id: 'a7d7c3a1-686f-4212-a2c1-9c3669d242b5', classLabel: 'Fixture class',
          section: 'A', subjectLabel: 'Fixture math', title: 'Fixture homework due on leap day',
          instructions: 'Synthetic homework only.', dueOn: selected, submissionRevision: null}]); return true;
      }
      if (mode === 'homework-outage' && homework?.[1] === school && student && request.method === 'GET') {
        trace.push({ schoolId: school, endpoint: 'my-student-homework', on: null, method: 'GET', status: 503 });
        json(503, {}); return true;
      }
      const parts = scopePath.exec(path.pathname);
      if (mode === null || !parts) return false;
      const [, schoolId, endpoint] = parts;
      const on = path.searchParams.get('on');
      const own = request.method === 'GET' && student && schoolId === school;
      const exact = (on === selected || on === empty) && path.searchParams.size === 1;
      const status = endpoint === 'my-student'
        ? (own && !revoked && !path.search ? 200 : 404)
        : (!own || !exact || mode === '404' ? 404 : mode === 'partial' ? 206 : 200);
      trace.push({ schoolId, endpoint, on, method: request.method, status });
      const headers = { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' };
      if (status === 404) { response.writeHead(status, headers); response.end(); return true; }
      if (endpoint === 'my-student') {
        response.writeHead(status, headers);
        response.end(JSON.stringify({ displayName: 'Fixture Student' }));
        return true;
      }
      if (mode === 'revoked') revoked = true;
      if (mode === 'no-private-cache') headers['Cache-Control'] = 'public, max-age=60';
      const body = JSON.stringify({
        schoolId, on: mode === 'wrong-date' ? '2028-02-28' : on,
        yearId: 'a7d7c3a1-686f-4212-a2c1-9c3669d242b1',
        classId: 'a7d7c3a1-686f-4212-a2c1-9c3669d242b2',
        termId: 'a7d7c3a1-686f-4212-a2c1-9c3669d242b3',
        regularPeriods: on === empty ? [] : [{
          id: 'a7d7c3a1-686f-4212-a2c1-9c3669d242b4', subjectCode: 'MATH_2',
          subjectLabel: 'Fixture algebra', startsAt: '09:05', endsAt: '10:00',
        }],
      });
      headers['Content-Length'] = Buffer.byteLength(body);
      if (mode === 'partial' || mode === 'ranged')
        headers['Content-Range'] = 'bytes 0-' + (headers['Content-Length'] - 1) + '/' + (headers['Content-Length'] + 100);
      response.writeHead(status, headers);
      response.end(body);
      return true;
    },
  };
}

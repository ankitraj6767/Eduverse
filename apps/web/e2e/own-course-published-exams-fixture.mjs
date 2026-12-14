// TEST ONLY: isolated control and SSR-API trace for the ordinary synthetic learner exam schedule.
export const ownCoursePublishedExamsHealth = '/health/own-course-published-exams';
const exact = /^\/api\/v1\/schools\/([0-9a-f-]+)\/my-learning\/courses\/([0-9a-f-]+)\/published-exams$/;
const result = /^\/api\/v1\/schools\/([0-9a-f-]+)\/my-exams\/([0-9a-f-]+)\/result$/;
const adjacent = /^\/api\/v1\/schools\/[0-9a-f-]+\/(?:my-exams(?:\/|$)|my-learning\/)/;
const resultModes = ['result-released', 'result-missing', 'result-outage', 'result-stale', 'result-partial', 'result-late-denied'];
const modes = [null, 'whole', 'partial', 'ranged', 'wrong-course', 'empty', 'revoked', ...resultModes];
const id = (n) => 'ab04f9a2-4c27-4580-af50-' + String(n).padStart(12, '0');

export function createOwnCoursePublishedExamsFixture({ school, course, learnerToken }) {
  let mode = null;
  const trace = [];
  let hasReadResult = false;
  return {
    async route({ path, request, response, read, json, studentAccountActive }) {
      if (path.pathname === ownCoursePublishedExamsHealth) {
        if (request.method === 'GET') { json(200, trace); return true; }
        if (request.method !== 'POST') { json(405, {}); return true; }
        let input;
        try { input = JSON.parse(await read(request)); } catch { json(400, {}); return true; }
        if (!input || !modes.includes(input.mode)) { json(400, {}); return true; }
        mode = input.mode;
        hasReadResult = false;
        if (input.reset === true) trace.length = 0;
        json(200, { mode });
        return true;
      }
      if (mode === null) return false;
      const choice = result.exec(path.pathname);
      if (choice && resultModes.includes(mode)) {
        const [, tenant, exam] = choice;
        const own = request.headers.authorization === 'Bearer ' + learnerToken;
        const status = request.method !== 'GET' ? 405 : path.search ? 400 :
          tenant !== school || exam !== id(1) || !own || !studentAccountActive || mode === 'result-missing' ? 404 :
          mode === 'result-outage' ? 503 : mode === 'result-partial' ? 206 : 200;
        trace.push({ school: tenant, exam, method: request.method, hasQuery: path.search !== '', own, status });
        hasReadResult = true;
        response.setHeader('Cache-Control', 'no-store');
        json(status, status === 200 || status === 206 ?
          { version: 2, status: 'SCORED', points: 34.25, maximumPoints: 40, gradeLabel: 'Synthetic released grade' } : {});
        return true;
      }
      const selected = exact.exec(path.pathname);
      if (!selected) {
        if (adjacent.test(path.pathname) && (request.method !== 'GET' ||
            path.pathname.includes('/my-exams') || path.pathname.endsWith('/published-exams')))
          trace.push({ unexpected: path.pathname, method: request.method });
        return false;
      }
      const [, tenant, chosen] = selected;
      const own = request.headers.authorization === 'Bearer ' + learnerToken;
      const hasQuery = path.search !== '';
      const record = { school: tenant, course: chosen, method: request.method, hasQuery, own };
      const deny = (status) => {
        trace.push({ ...record, status });
        response.writeHead(status, { 'Cache-Control': 'no-store' });
        response.end();
        return true;
      };
      if (request.method !== 'GET') return deny(405);
      if (hasQuery) return deny(400);
      if (tenant !== school || chosen !== course || !own || !studentAccountActive || mode === 'revoked' ||
          (mode === 'result-late-denied' && hasReadResult)) return deny(404);

      const isFault = ['partial', 'ranged', 'wrong-course'].includes(mode);
      const stale = mode === 'result-stale' && hasReadResult;
      const payload = {
        courseId: mode === 'wrong-course' ? id(900) : course,
        fromSchoolDay: stale ? '2090-06-03' : '2090-06-01',
        exams: mode === 'empty' || stale ? [] : [{
          id: id(1), title: isFault ? 'Unverified synthetic exam must not appear' : 'Fictional microscope exam',
          subjectLabel: 'Fixture science', examOn: '2090-06-02', startsAt: '09:05', endsAt: '09:45',
        }],
        truncated: false,
      };
      const body = JSON.stringify(payload);
      const length = Buffer.byteLength(body);
      const status = mode === 'partial' ? 206 : 200;
      const headers = { 'Content-Type': 'application/json', 'Cache-Control': 'no-store', 'Content-Length': length };
      if (mode === 'partial' || mode === 'ranged') headers['Content-Range'] = 'bytes 0-' + (length - 1) + '/' + (length + 50);
      trace.push({ ...record, status });
      response.writeHead(status, headers);
      response.end(body);
      return true;
    },
  };
}

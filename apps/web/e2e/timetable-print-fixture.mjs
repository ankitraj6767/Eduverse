// TEST ONLY: temporarily trace ordinary school API calls during the exact print flow.
export function createTimetablePrintFixture({ school, year, classId, term }) {
  const target = `/api/v1/schools/${school}/academic-years/${year}/classes/${classId}/terms/${term}/timetable`;
  let mode = 'off';
  let periods = [];
  let writes = [];
  return {
    async health(request, read, json) {
      if (request.method === 'GET') return json(200, { periods, writes });
      if (request.method !== 'POST') return json(405, {});
      const { mode: next } = JSON.parse(await read(request));
      if (!['off', 'ready', 'unavailable'].includes(next)) return json(400, {});
      if (mode === 'off' || next === 'off') { periods = []; writes = []; }
      mode = next;
      return json(200, { mode });
    },
    observe(path, request) {
      if (mode === 'off' || !path.pathname.startsWith('/api/v1/schools/')) return;
      const call = { method: request.method, path: path.pathname + path.search };
      if (request.method !== 'GET') writes.push(call);
      if (/\/terms\/[^/]+\/timetable$/.test(path.pathname)) periods.push(call);
    },
    unavailable(path, request) {
      return mode === 'unavailable' && request.method === 'GET' && path.pathname === target;
    },
  };
}

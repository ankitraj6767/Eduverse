// Only the isolated synthetic Sports persona can reach these fixture endpoints.
const id = (n) => '75c78a30-ba28-4554-8325-' + String(n).padStart(12, '0');
const enabled = id(100), off = id(101);
const grants = ['sports.teams.read', 'sports.teams.manage'];
const memberSchools = [
  { id: enabled, slug: 'fictional-sports-enabled', displayName: 'Fictional Sports School', permissions: grants },
  { id: off, slug: 'fictional-sports-off', displayName: 'Fictional School without Sports', permissions: [] },
];
export const sportsTeamCookie = 'fixture-sports-team=enabled';
export const sportsTeamHealth = '/health/sports-team';
export function createSportsTeamFixture() {
  const rows = Array.from({ length: 25 }, (_, i) => ({
    id: id(i + 1), code: 'TEAM_' + (i + 1), label: 'Fictional Team ' + (i + 1), revision: 0,
  }));
  const trace = [];
  const readCalls = () => trace.slice();
  async function route(path, request, response, read, json) {
    if (path.pathname === '/api/v1/me/schools' && request.method === 'GET') return json(200, memberSchools);
    const match = path.pathname.match(/^\/api\/v1\/schools\/([a-f0-9-]+)\/sports\/teams$/);
    if (!match) return json(404, {});
    const [, school] = match;
    const event = { school, method: request.method, query: path.search };
    trace.push(event);
    response.setHeader('Cache-Control', 'no-store');
    if (school === off) return json(403, {});
    if (school !== enabled) return json(403, {});
    if (request.method === 'GET') {
      const after = path.searchParams.get('after');
      const limit = path.searchParams.get('limit') ?? '25';
      if ([...path.searchParams.keys()].some((key) => key !== 'after' && key !== 'limit') ||
          path.searchParams.getAll('after').length > 1 || path.searchParams.getAll('limit').length > 1 ||
          !/^(?:[1-9]|1[0-9]|2[0-5])$/.test(limit) ||
          (after !== null && !/^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/.test(after))) return json(400, {});
      return json(200, rows.filter((team) => after === null || team.id > after).slice(0, Number(limit)));
    }
    if (request.method !== 'POST') return json(405, {});
    const body = JSON.parse(await read(request));
    if (!body || typeof body !== 'object' || Array.isArray(body) || Object.keys(body).length !== 2 ||
        typeof body.code !== 'string' || typeof body.label !== 'string') return json(400, {});
    const { code, label } = body;
    // The fixture verifies the browser sends the reviewed names in the backend's canonical form.
    if (!/^[A-Z0-9][A-Z0-9_-]{0,31}$/.test(code) || label.trim() !== label || !label.length || [...label].length > 100)
      return json(400, {});
    event.body = { code, label };
    if (rows.some((entry) => entry.code === code)) return json(409, {});
    const team = { id: id(rows.length + 1), code, label, revision: 0 };
    rows.push(team);
    return json(201, { id: team.id, revision: team.revision });
  }
  return { readCalls, route };
}

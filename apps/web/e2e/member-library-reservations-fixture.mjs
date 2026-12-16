// TEST ONLY: member-library reservation synthetic rows. Not imported by Next.
const book = '77f319f7-0dc6-4608-adab-090000000001';
const idAt = (i) => '1ded01ff-6fe7-443a-83ef-' + String(i).padStart(12,'0');
const reserveId = idAt(100);
const reserveRow = {
  id:reserveId, bookId:book, title:'Synthetic Library Volume 01', state:'READY', position:1, expiresOn:'2026-12-04', revision:0,
  actor:'fixture-reservation-private-actor',
};
export function createMemberLibraryReservationsFixture({ school, studentToken, familyToken, child, library, activeLearner, link }) {
  const calls = [];
  let mode = null, own = [], operations = new Map();
  const familyRows = Array.from({ length:25 }, (_, i) => ({ ...reserveRow, id:idAt(i+1), title:'Synthetic linked reservation ' + (i+1),
    state:'WAITING', position:i+1, studentId:child }));
  const tracePath = '/health/member-library-reservations';
  async function health(request, read, json) {
    if (request.method === 'GET') return json(200,calls);
    if (request.method !== 'POST') return json(405,{});
    const input = JSON.parse(await read(request));
    if (![null,'on','off','ambiguous','revoked','stale','history-partial','history-complete','cancel-receipt-plain'].includes(input.mode)) return json(400,{});
    mode = input.mode;
    if (input.reset) { calls.length=0; own=mode==='cancel-receipt-plain'?[{...reserveRow}]:[]; operations=new Map(); }
    return json(200,{mode});
  }
  async function api(path, request, read, json, response) {
    if (mode === null) return false;
    const reader = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-library\/reservations(?:\/(capabilities)|\/children\/([0-9a-f-]+))?$/);
    const writer = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/my-library\/books\/([0-9a-f-]+)\/reservations(?:\/([0-9a-f-]+)\/cancellation)?$/);
    if ((reader ?? writer)?.[1] !== school) return false;
    const reply = (status, body={}) => { json(status,body); return true; };
    const student = request.headers.authorization === 'Bearer ' + studentToken;
    const guardian = request.headers.authorization === 'Bearer ' + familyToken;
    const enabled = library() && mode !== 'off';
    const learner = enabled && student && activeLearner();
    const linked = enabled && guardian && link() && mode !== 'revoked';
    if (reader) {
      if (request.method !== 'GET') return reply(405);
      if (reader[2]) return reply(200,{ enabled:learner, canReadLinkedChildren:linked });
      if (reader[3] ? !linked || reader[3] !== child : !learner) return reply(404);
      const after = path.searchParams.get('after') ?? '';
      const limit = Number(path.searchParams.get('limit') ?? '30');
      calls.push({action:'read', linked:!!reader[3], after});
      const ownHistory = mode === 'history-partial' || mode === 'history-complete' ? [reserveRow] : own;
      return reply(mode === 'history-partial' ? 206 : 200,
        (reader[3] ? familyRows : ownHistory).filter(({id}) => id > after).slice(0,limit));
    }
    if (!learner || writer[2] !== book) return reply(404);
    const input = JSON.parse(await read(request));
    if (!writer[3] && request.method === 'POST') {
      calls.push({ action:'reserve', input });
      if (!/^[0-9a-f-]{36}$/.test(input.operationId ?? '')) return reply(400);
      if (operations.has(input.operationId)) return reply(200,{id:reserveId,revision:0});
      if (own.length) return reply(409);
      own=[{...reserveRow}]; operations.set(input.operationId,true);
      return mode === 'ambiguous' ? reply(503) : reply(201,{id:reserveId,revision:0});
    }
    if (writer[3] && request.method === 'PUT') {
      calls.push({ action:'cancel', input });
      const target = own.find(({id}) => id === writer[3]);
      if (!target) return reply(404);
      if (mode === 'stale' || target.revision !== input.expectedRevision || !['WAITING','READY'].includes(target.state)) return reply(409);
      Object.assign(target,{state:'CANCELLED',position:null,revision:1});
      if (mode==='cancel-receipt-plain') {
        response.writeHead(200,{'Content-Type':'text/plain'});
        response.end(JSON.stringify({id:target.id,revision:1}));
        return true;
      }
      return reply(200,{id:target.id,revision:1});
    }
    return reply(405);
  }
  return { tracePath, health, api };
}

// TEST ONLY: synthetic facilities and historic timezone cases. Not deployed.
const category = '09cbfc22-552a-4300-9ec3-000000000001';
const room = 'cb0670ce-3647-4a76-8cbd-000000000001';
const reservation = 'ae1bc2fe-a268-4f89-840c-000000000001';
const newReservation = 'ae1bc2fe-a268-4f89-840c-000000000002';
const timezone = 'America/New_York';
const fallDay = '2027-11-07';
const seed = { id:reservation, startsAt:fallDay+'T01:45:00-04:00', endsAt:fallDay+'T01:15:00-05:00',
  timezone, state:'BOOKED', revision:0, owner:'private-fixture-booker', title:'private-fixture-booking-title' };
export function createFacilitiesFixture({ school, accessToken }) {
  const calls = [];
  let mode = null, today = '2027-10-01', rows = [{ ...seed }], operations = new Map();
  let releaseOwnCancel, ownReceiptVisible=false;
  const upcomingModes = ['own-upcoming','own-upcoming-empty','own-upcoming-partial','own-upcoming-overflow','own-upcoming-cancel','own-upcoming-cancel-lost-ack'];
  const ownCancelMode = () => mode === 'own-upcoming-cancel' || mode === 'own-upcoming-cancel-lost-ack';
  const tracePath = '/health/facilities';
  const catalogueGrants = () => mode === 'catalog' ? ['facilities.catalog.read'] : null;
  function observe(path, request) {
    if ((mode !== 'catalog' && !upcomingModes.includes(mode)) || request.headers.authorization !== 'Bearer ' + accessToken() ||
        !path.pathname.startsWith('/api/v1/schools/')) return;
    const route = path.pathname.split('/').slice(5);
    if (route.some((segment) => segment.includes('calendar'))) calls.push({ action:'calendar-request' });
    if (route[0] === 'facilities' && route.includes('reservations') &&
        !path.pathname.endsWith('/reservations/mine/upcoming')) calls.push({ action:'reservation-request' });
    if (route[0] === 'facilities' && request.method !== 'GET') calls.push({ action:'facility-write-request' });
  }
  async function health(request, read, json) {
    if (request.method === 'GET') return json(200,calls);
    if (request.method !== 'POST') return json(405,{});
    const body = JSON.parse(await read(request));
    if (![null,'off','book','schedule','scheduler','catalog','own-receipt','own-receipt-partial',...upcomingModes].includes(body.mode)) return json(400,{});
    if (body.releaseOwnCancel || body.reset) {
      releaseOwnCancel?.();
      releaseOwnCancel=undefined;
    }
    if (body.reset) { calls.length = 0; rows = [{ ...seed }]; operations = new Map(); ownReceiptVisible=false; }
    if (typeof body.ownReceiptVisible==='boolean') ownReceiptVisible=body.ownReceiptVisible;
    if (body.schoolToday) today = body.schoolToday;
    mode = body.mode;
    return json(200,{ mode });
  }
  async function api(path, request, read, json, response) {
    const upcoming = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/facilities\/categories\/([0-9a-f-]+)\/items\/([0-9a-f-]+)\/reservations\/mine\/upcoming$/);
    if (upcoming && upcomingModes.includes(mode)) {
      const [, tenant, cat, facility] = upcoming;
      const day = ownCancelMode() ? '2099-11-03' : fallDay;
      const exact = tenant === school && cat === category && facility === room && path.search === '?from=' + day + '&to=' + day;
      calls.push({ action:'own-upcoming', method:request.method, exact });
      response.setHeader('Cache-Control','no-store');
      if (!exact || request.method !== 'GET' || request.headers.authorization !== 'Bearer ' + accessToken()) {
        response.writeHead(404); response.end(); return true;
      }
      if (mode === 'own-upcoming-overflow') { response.writeHead(422); response.end(); return true; }
      if (mode === 'own-upcoming-partial') response.setHeader('Content-Range','bytes 0-10/500');
      const { id, startsAt, endsAt, state, revision } = seed;
      const reservations=ownCancelMode()
        ? rows.filter(row=>row.id===reservation&&row.state==='BOOKED').map(row=>({
          id:row.id, startsAt:day+'T10:00:00-05:00', endsAt:day+'T11:00:00-05:00', timezone, state:row.state, revision:row.revision,
        }))
        : mode === 'own-upcoming-empty' ? [] : [{ id, startsAt, endsAt, timezone, state, revision }];
      json(200,{ schoolId:tenant, categoryId:cat, facilityId:facility, from:day, to:day, windowTimezone:timezone, reservations });
      return true;
    }
    const ownMatch = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/facilities\/categories\/([0-9a-f-]+)\/items\/([0-9a-f-]+)\/reservations\/([0-9a-f-]+)\/own-cancellation$/);
    if (ownMatch && ['own-receipt','own-receipt-partial','own-upcoming-cancel-lost-ack'].includes(mode)) {
      const [, tenant, cat, facility, target] = ownMatch;
      const exact = tenant === school && cat === category && facility === room && target === reservation;
      calls.push({ action:'own-cancellation', method:request.method, exact });
      response.setHeader('Cache-Control','no-store');
      if (!exact || request.method !== 'GET' || path.search ||
          request.headers.authorization !== 'Bearer ' + accessToken()) {
        response.writeHead(404);
        response.end();
        return true;
      }

      if (mode === 'own-upcoming-cancel-lost-ack'&&(!ownReceiptVisible||!rows.some(row=>row.id===target&&row.state==='CANCELLED'))){
        response.writeHead(404); response.end(); return true;
      }
      if (mode === 'own-receipt-partial') response.setHeader('Content-Range','bytes 0-10/70');
      json(mode === 'own-receipt-partial' ? 206 : 200, { id:target, state:'CANCELLED', revision:1 });
      return true;
    }
    const match = path.pathname.match(/^\/api\/v1\/schools\/([0-9a-f-]+)\/facilities\/(capabilities|categories)(?:\/([0-9a-f-]+)\/items(?:\/([0-9a-f-]+)(?:\/reservations(?:\/([0-9a-f-]+)\/(cancellation))?)?)?)?$/);
    if (!match || mode === null || match[1] !== school) return false;
    const [, , type, cat, facility, resv, cancellation] = match;
    const isSchedule = path.pathname.includes('/reservations');
    const reply = (status, body = {}) => { json(status, body); return true; };
    if (request.headers.authorization !== 'Bearer ' + accessToken() || mode === 'off') return reply(403);
    if (type === 'capabilities') {
      if (['own-receipt','own-receipt-partial',...upcomingModes].includes(mode) && request.method === 'GET')
        response.setHeader('Cache-Control','no-store');
      if (mode === 'catalog' && request.method === 'GET') {
        response.setHeader('Cache-Control','no-store');
        calls.push({ action:'capabilities' });
      }
      return reply(200,{ canReadCatalogue:mode==='catalog', canManageCatalogue:false,
        canReadReservations:['schedule','scheduler'].includes(mode), canBook:['book','own-receipt','own-receipt-partial',...upcomingModes].includes(mode), canManageReservations:mode==='scheduler',
        schoolToday:today, timezone });
    }
    if (cat && cat !== category || facility && facility !== room) return reply(404);
    if (request.method === 'GET') {
      calls.push({ action:isSchedule?'schedule':facility?'detail':cat?'items':'categories' });
      if (isSchedule) {
        if (!['schedule','scheduler'].includes(mode)) return reply(403);
        if (path.searchParams.get('from') !== fallDay || path.searchParams.get('to') !== fallDay) return reply(400);
        const limit=Number(path.searchParams.get('limit')), after=path.searchParams.get('after');
        if (!Number.isInteger(limit) || limit<1 || limit>100 || (after && !/^[0-9a-f-]{36}$/.test(after))) return reply(400);
        response.setHeader('Cache-Control','no-store');
        if (limit===1) calls.push({action:'schedule-exact',after});
        return reply(200,rows.filter(row=>!after||row.id>after).sort((a,b)=>a.id.localeCompare(b.id)).slice(0,limit));
      }
      if (mode !== 'catalog') return reply(403);
      if (facility) response.setHeader('Cache-Control','no-store');
      const item = { id:room, categoryId:category, code:'SYNTH-CONF', label:'Synthetic conference room', capacity:8, state:'AVAILABLE', revision:0 };
      return !cat ? reply(200,[{id:category, code:'SYNTH', label:'Synthetic rooms', enabled:true, revision:0}])
        : facility ? reply(200,item) : reply(200,[item]);
    }
    const input = JSON.parse(await read(request));
    if (cancellation && request.method === 'PUT') {
      calls.push({ action:'cancel', input });
      if (mode !== 'scheduler' && (!ownCancelMode() || resv !== reservation || path.search)) return reply(403);
      const row = rows.find(({ id }) => id===resv);
      if (!row || row.state !== 'BOOKED' || input.expectedRevision !== 0) return reply(409);
      if(mode==='own-upcoming-cancel-lost-ack'){
        await new Promise(resolve=>{releaseOwnCancel=resolve;});
        row.state='CANCELLED'; row.revision=1;
        calls.push({action:'own-cancel-lost-ack'});
        return reply(503); // committed, but the client cannot use this response as a receipt
      }
      row.state = 'CANCELLED'; row.revision = 1;
      response.setHeader('Cache-Control','no-store');
      return reply(200,{id:row.id, revision:1});
    }
    if (isSchedule && request.method === 'POST') {
      calls.push({ action:'book',input });
      if (mode !== 'book') return reply(403);
      const old = operations.get(input.operationId);
      if (old) {
        if (JSON.stringify(old) !== JSON.stringify(input)) return reply(409);
        response.setHeader('Cache-Control','no-store');
        return reply(200,{id:newReservation,revision:0});
      }
      if (!input.startsAt.endsWith('-04:00') || !input.endsAt.endsWith('-05:00') || !input.operationId) return reply(400);
      operations.set(input.operationId,input);
      return reply(503);
    }
    return reply(405);
  }
  return { tracePath, health, api, catalogueGrants, observe };
}

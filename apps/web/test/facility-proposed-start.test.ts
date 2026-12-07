import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { compileFunction } from 'node:vm';
import { readProposedStartJson, reviewProposedStart, reviewProposedWindow } from '../app/workspace/[schoolId]/facilities/proposed-start-review.ts';
import { validFacilityOffsets } from '../lib/facility-time.ts';

const scope = { category:'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa', facility:'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' };
const input = {
  school:'cccccccc-cccc-4ccc-8ccc-cccccccccccc', selection:'e'.repeat(65)+'..nonce.cut.tag',
  shownRevision:3, shownZone:'America/New_York', day:'2027-11-07', minute:'01:15',
};
const cap = { canReadCatalogue:true, schoolToday:'2027-10-01', timezone:'America/New_York' };
const venue = { id:scope.facility, categoryId:scope.category, revision:input.shownRevision };
function scenario(opts: {
  origin?:boolean; signed?:boolean; caps?:readonly (typeof cap)[]; item?:typeof venue; offsets?:string[]; broken?:boolean;
  offsetsFor?:(day:string,minute:string,zone:string)=>string[];
} = {}) {
  const events:string[] = [];
  let reads = 0;
  return {
    events,
    deps:{
      async sameOrigin() { events.push('origin'); return opts.origin ?? true; },
      async open(school:string, selection:string) {
        events.push('membership and sealed detail');
        if (opts.signed === false || school !== input.school || selection !== input.selection) return null;
        return {
          scope,
          async capability() {
            events.push('capability');
            return (opts.caps ?? [cap,cap])[reads++];
          },
          async venue() {
            events.push('exact facility');
            if (opts.broken) throw new Error('SYNTHETIC_PRIVATE_FAILURE_MUST_NOT_RENDER');
            return opts.item ?? venue;
          },
        };
      },
      offsets(day:string, minute:string, zone:string) {
        events.push('calculate:'+day+'T'+minute+' '+zone);
        return opts.offsetsFor?.(day,minute,zone) ?? opts.offsets ?? ['-04:00','-05:00'];
      },
    },
  };
}

test('catalogue authority and exact facility are independently checked before a proposed minute', async () => {
  const s=scenario();
  assert.deepEqual(await reviewProposedStart(input,s.deps), {
    kind:'checked', day:'2027-11-07', minute:'01:15', timezone:'America/New_York',
    offsets:['-04:00','-05:00'],
  });
  assert.deepEqual(s.events,[
    'origin','membership and sealed detail','capability','exact facility','capability',
    'calculate:2027-11-07T01:15 America/New_York',
  ]);
});

test('catalogue-only action distinguishes a civil-time gap, singular offset and repeated hour', async () => {
  for (const offsets of [[],['+05:45'],['+11:00','+10:30']]) {
    const s=scenario({offsets});
    const result=await reviewProposedStart(input,s.deps);
    assert.equal(result.kind,'checked');
    if (result.kind === 'checked') assert.deepEqual(result.offsets,offsets);
  }
});

test('no origin, foreign school, changed or unbound selection, or revoked catalogue never disclose a time', async () => {
  for (const [req,opts,events] of [
    [input,{origin:false},['origin']],
    [{...input,school:'00111111-1111-4111-8111-111111111111'},{},['origin','membership and sealed detail']],
    [{...input,selection:input.selection.replace('nonce','other')},{},['origin','membership and sealed detail']],
    [input,{signed:false},['origin','membership and sealed detail']],
    [input,{caps:[{...cap,canReadCatalogue:false}]},['origin','membership and sealed detail','capability']],
    [input,{caps:[cap,{...cap,canReadCatalogue:false}]},['origin','membership and sealed detail','capability','exact facility','capability']],
  ] as const) {
    const s=scenario(opts);
    assert.equal((await reviewProposedStart(req,s.deps)).kind,'denied');
    assert.deepEqual(s.events,events);
  }
});

test('changed facility, category, revision, zone, day or malformed offsets do not publish stale context', async () => {
  for (const opts of [
    {item:{...venue,id:'wrong'}}, {item:{...venue,categoryId:'wrong'}}, {item:{...venue,revision:4}},
    {caps:[{...cap,timezone:'Europe/London'}]}, {caps:[cap,{...cap,timezone:'Europe/London'}]},
    {caps:[cap,{...cap,schoolToday:'2027-10-02'}]}, {broken:true},
    {offsets:['+19:00']}, {offsets:['+00:00','+00:00']}, {offsets:['+00:00','+01:00','+02:00']},
  ]) {
    const s=scenario(opts);
    const result=await reviewProposedStart(input,s.deps);
    assert.equal(result.kind,'unverified');
    assert.doesNotMatch(JSON.stringify(result),/SYNTHETIC_PRIVATE|America\/New_York|Europe\/London|2027-11-07|01:15/);
  }
});

test('only one real local date and minute inside the bounded window reach calculation', async () => {
  for (const req of [
    {...input,day:'2027-02-29'}, {...input,day:'2027-09-30'}, {...input,day:'2027-12-31'},
    {...input,minute:'24:00'}, {...input,minute:'01:15:00'}, {...input,participant:'unsolicited'},
    {...input,shownRevision:NaN}, {...input,selection:'nonopaque'},
  ]) {
    const s=scenario();
    assert.equal((await reviewProposedStart(req,s.deps)).kind,'invalid');
    assert.equal(s.events.some((item) => item.startsWith('calculate:')),false);
  }
  const s=scenario();
  assert.equal((await reviewProposedStart({...input,day:'2027-12-30'},s.deps)).kind,'checked');
});

const springClock = { ...cap, schoolToday:'2027-03-01' };
const springWindow = { ...input, day:'2027-03-14', minute:'01:30', endMinute:'03:30' };

test('one verified facility clock computes true elapsed time through a spring jump', async () => {
  const s=scenario({caps:[springClock,springClock],offsetsFor:validFacilityOffsets});
  assert.deepEqual(await reviewProposedWindow(springWindow,s.deps), {
    kind:'elapsed', day:'2027-03-14', minute:'01:30', endMinute:'03:30',
    timezone:'America/New_York', elapsedMinutes:60,
  });
  assert.deepEqual(s.events,[
    'origin','membership and sealed detail','capability','exact facility','capability',
    'calculate:2027-03-14T01:30 America/New_York','calculate:2027-03-14T03:30 America/New_York',
  ]);
});

test('missing, repeated, equal and reversed school times never report elapsed minutes', async () => {
  for (const [input,caps] of [
    [{...springWindow,endMinute:'02:30'},[springClock,springClock]],
    [{...springWindow,minute:'02:30'},[springClock,springClock]],
    [{...springWindow,endMinute:'01:30'},[springClock,springClock]],
    [{...springWindow,endMinute:'00:30'},[springClock,springClock]],
    [{...springWindow,day:'2027-11-07',minute:'00:30',endMinute:'01:30'},[cap,cap]],
    [{...springWindow,day:'2027-11-07',minute:'01:30',endMinute:'02:30'},[cap,cap]],
  ] as const) {
    const s=scenario({caps,offsetsFor:validFacilityOffsets});
    const result=await reviewProposedWindow(input,s.deps);
    assert.equal(result.kind,'invalid');
    assert.doesNotMatch(JSON.stringify(result),/elapsedMinutes|America\/New_York|2027-/);
    assert.equal(s.events.filter((event)=>event==='exact facility').length,1);
  }
});

test('window input is distinct and no calculation survives a stale or unauthorized basis', async () => {
  for (const raw of [input,{...springWindow,endMinute:'24:00'},{...springWindow,endMinute:'03:30-04:00'},
    {...springWindow,endDay:'2027-03-15'},{...springWindow,participant:'unsolicited'}]) {
    const s=scenario();
    assert.equal((await reviewProposedWindow(raw,s.deps)).kind,'invalid');
    assert.deepEqual(s.events,['origin']);
  }
  const start=scenario();
  assert.equal((await reviewProposedStart(springWindow,start.deps)).kind,'invalid');
  assert.deepEqual(start.events,['origin']);
  for(const [raw,opts,expected] of [
    [springWindow,{origin:false},'denied'],
    [{...springWindow,school:'00111111-1111-4111-8111-111111111111'},{},'denied'],
    [springWindow,{caps:[springClock,{...springClock,canReadCatalogue:false}]},'denied'],
    [springWindow,{caps:[springClock,{...springClock,timezone:'Europe/London'}]},'unverified'],
    [springWindow,{caps:[springClock,{...springClock,schoolToday:'2027-03-02'}]},'unverified'],
    [springWindow,{caps:[springClock,springClock],item:{...venue,revision:4}},'unverified'],
    [springWindow,{caps:[springClock,springClock],item:{...venue,categoryId:'other'}},'unverified'],
  ] as const) {
    const s=scenario(opts);
    const result=await reviewProposedWindow(raw,s.deps);
    assert.equal(result.kind,expected);
    assert.equal(s.events.some((event)=>event.startsWith('calculate:')),false);
    assert.doesNotMatch(JSON.stringify(result),/elapsedMinutes|Europe\/London|2027-03-14/);
  }
});

test('planning source accepts only verified complete bounded private JSON', async () => {
  const headers = { 'cache-control':'private, no-store', 'content-type':'application/json; charset=utf-8' };
  assert.deepEqual(await readProposedStartJson(new Response('{"ok":true}',{ headers })),{ok:true});
  for (const res of [
    new Response('{}',{status:202,headers}), new Response('{}',{status:206,headers}),
    new Response('{}',{headers:{...headers,'content-range':'bytes 0-1/5'}}),
    new Response('{}',{headers:{...headers,'cache-control':'private, max-age=30'}}),
    new Response('{}',{headers:{...headers,'content-type':'text/html'}}),
    new Response('[malformed',{headers}), new Response(null,{headers}),
    new Response('"'+ 'x'.repeat(4097) +'"',{headers}),
    new Response(new Uint8Array([0x22,0xff,0x22]),{headers}),
  ]) await assert.rejects(readProposedStartJson(res));
});

test('the actual server action asks only for the exact facility and capability with the same signed token', async () => {
  const source=readFileSync(new URL('../app/workspace/[schoolId]/facilities/proposed-start-action.ts',import.meta.url),'utf8');
  const body=stripTypeScriptTypes(source.replace(/^import [^\n]+\n/gm,'')
    .replace(/export async function (checkProposed(?:Start|Window))\(/g,'async function $1('));
  const bindingNames=[
    'headers','ApiError','memberships','response','appOrigin','key','sessionToken','facilityCaps','facilityItem',
    'openFacility','validFacilityOffsets','readProposedStartJson','reviewProposedStart','reviewProposedWindow',
  ];
  const requests:unknown[][]=[];
  const schoolOrigin='http://127.0.0.1:3000', token='fictional-actor-token';
  let permissions=['facilities.catalog.read'];
  let chosenKind='detail';
  let declaredOrigin=schoolOrigin;
  const bridge=compileFunction(body+'\nreturn {checkProposedStart, checkProposedWindow};',bindingNames)(
    async()=>new Headers({origin:declaredOrigin}), class extends Error { status=0; },
    async(actor:string)=>{assert.equal(actor,token);return [{id:input.school,permissions}];},
    async(...args:unknown[])=>{
      requests.push(args);
      const uri=String(args[0]);
      return Response.json(uri.endsWith('/capabilities') ? cap : venue,{headers:{'cache-control':'no-store'}});
    }, ()=>schoolOrigin, ()=>new Uint8Array(32), async()=>token,
    {parse:(value:unknown)=>value}, {parse:(value:unknown)=>value},
    async(_key:Uint8Array,value:string,actor:string,school:string)=>{
      assert.equal(value,input.selection); assert.equal(actor,token); assert.equal(school,input.school);
      return {kind:chosenKind,...scope};
    },
    validFacilityOffsets,readProposedStartJson,reviewProposedStart,reviewProposedWindow,
  ) as {
    checkProposedStart:(unknownInput:unknown)=>ReturnType<typeof reviewProposedStart>;
    checkProposedWindow:(unknownInput:unknown)=>ReturnType<typeof reviewProposedWindow>;
  };
  assert.equal((await bridge.checkProposedStart(input)).kind,'checked');
  const base='/api/v1/schools/'+input.school+'/facilities';
  assert.deepEqual(requests,[
    [base+'/capabilities',token],
    [base+'/categories/'+scope.category+'/items/'+scope.facility,token],
    [base+'/capabilities',token],
  ]);
  requests.length=0;
  const window=await bridge.checkProposedWindow({...input,minute:'02:15',endMinute:'02:45'});
  assert.equal(window.kind,'elapsed');
  if(window.kind==='elapsed') assert.equal(window.elapsedMinutes,30);
  assert.deepEqual(requests,[[base+'/capabilities',token],[base+'/categories/'+scope.category+'/items/'+scope.facility,token],[base+'/capabilities',token]]);
  requests.length=0;
  permissions=['facilities.reservations.book']; // Booking does not imply catalogue access.
  assert.equal((await bridge.checkProposedStart(input)).kind,'denied');
  permissions=['facilities.catalog.read'];
  chosenKind='booked-reservation';
  assert.equal((await bridge.checkProposedStart(input)).kind,'denied');
  chosenKind='detail';
  declaredOrigin='http://127.0.0.1:3005';
  assert.equal((await bridge.checkProposedStart(input)).kind,'denied');
  assert.deepEqual(requests,[]);
});

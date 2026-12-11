import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { compileFunction } from 'node:vm';
import { createElement, type ReactNode } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import ts from 'typescript';
import { openLibraryReservation, sealLibraryReservation } from '../lib/member-library-reservation-ticket.ts';

const web = fileURLToPath(new URL('../', import.meta.url)), external = createRequire(import.meta.url);
const id = (n: number) => '86b48640-aba4-4d1b-98d9-' + String(n).padStart(12, '0');
const school = id(1), memberSchool = { id: school, slug: 'fictional-school', displayName: 'Fictional school' };
const people = Array.from({ length: 25 }, (_, i) => ({ studentId: id(i + 10), displayName: 'Fictional child ' + (i + 1) }));
const after = people[23]!.studentId, selected = people[24]!;
const workspace = '/workspace/' + school, api = '/api/v1/schools/' + school;
const exactHistory = api + '/my-library/reservations/children/' + selected.studentId + '?limit=25';
const denied = new Error('fixture-not-found');

const book = { cursor: id(81), title: 'Fictional exact edition', author: null, isbn: null, activeCopies: 1 };
const bookSearch = { search: 'Fictional', after: id(80) };
const catalogueApi = api + '/my-library';
const catalogueRead = catalogueApi + '?limit=25&search=Fictional&after=' + bookSearch.after;
const capabilities = catalogueApi + '/reservations/capabilities';
const membership = '/api/v1/me/schools';
const ownerHistory = catalogueApi + '/reservations';
const ownerRows = Array.from({length:25}, (_,index) => ({
  id:id(101+index), bookId:id(201+index), title:'Fictional own reservation '+(index+1), state:'WAITING',
  position:1, expiresOn:'2028-02-29', revision:0,
}));
const ownerLast = ownerRows[24]!;
const cancelPath = catalogueApi + '/books/' + ownerLast.bookId + '/reservations/' + ownerLast.id + '/cancellation';

function fixture({ student = false }: { student?: boolean } = {}) {
  const reads: string[] = [], writes: {path:string;body:unknown}[] = [];
  const cache = new Map<string, Record<string, unknown>>();
  let token = 'fictional-family-session', current = true, copies = 1, withdrawn = false, enabled = student, catalogAllowed = true;
  let cancelled = false, loseCancellation = false;
  let reservationReply = (rows:unknown[]) => Response.json(rows);
  const confirmation: { selection: string; cancel: boolean }[] = [];
  const fetchFixture: typeof fetch = async (url, opts) => {
    assert.ok(url instanceof URL);
    assert.equal(url.origin, 'http://127.0.0.1:8080');
    assert.equal(opts?.cache, 'no-store');
    assert.equal(new Headers(opts?.headers).get('authorization'), 'Bearer ' + token);
    if (opts?.method === 'PUT') {
      assert.ok(student && enabled);
      assert.equal(url.pathname, cancelPath);
      assert.equal(opts.body, '{"expectedRevision":0}');
      writes.push({path:url.pathname,body:opts.body});
      cancelled = true;
      if (loseCancellation) throw new DOMException('Synthetic cancel timeout','TimeoutError');
      return Response.json({id:ownerLast.id,revision:1});
    }
    assert.equal(opts?.method, 'GET');
    reads.push(url.pathname + url.search);
    if (url.pathname === ownerHistory) {
      assert.ok(student && enabled);
      assert.equal(url.searchParams.get('limit'),'25');
      const cursor=url.searchParams.get('after');
      return reservationReply(ownerRows.filter(({id})=>!cursor||id>cursor).map((row)=>row.id===ownerLast.id&&cancelled
        ? {...row,state:'CANCELLED',position:null,revision:1}:row));
    }
    if (url.pathname === '/api/v1/me/schools') return Response.json([memberSchool]);
    if (url.pathname === capabilities)
      return Response.json({ enabled, canReadLinkedChildren: !student });
    if (url.pathname === catalogueApi + '/capability') return Response.json({ enabled: true });
    if (url.pathname === catalogueApi) {
      assert.ok(student);
      assert.equal(url.pathname + url.search, catalogueRead);
      if (!catalogAllowed) return new Response(null, { status: 403 });
      return Response.json(withdrawn ? [] : [{ ...book, activeCopies: copies }]);
    }
    if (url.pathname === api + '/my-recognition/capabilities') return new Response(null, { status: 404 });
    if (url.pathname === api + '/my-children') {
      assert.equal(url.searchParams.get('limit'), '25');
      const cursor = url.searchParams.get('after');
      return Response.json((current ? people : people.slice(0, 24)).filter(({ studentId }) => !cursor || studentId > cursor));
    }
    assert.equal(url.pathname + url.search, exactHistory);
    return reservationReply([{ id: id(90), bookId: id(91), title: 'Fictional held edition', state: 'WAITING',
      position: 1, expiresOn: '2028-02-29', revision: 0 }]);
  };
  function load(file: string): Record<string, unknown> {
    const known = cache.get(file);
    if (known) return known;
    const { outputText, diagnostics } = ts.transpileModule(readFileSync(file, 'utf8'), {
      fileName: file, reportDiagnostics: true, compilerOptions: { module: ts.ModuleKind.CommonJS,
        jsx: ts.JsxEmit.ReactJSX, target: ts.ScriptTarget.ES2022, esModuleInterop: true, ignoreDeprecations: '6.0' },
    });
    assert.deepEqual(diagnostics, []);
    const module = { exports: {} };
    cache.set(file, module.exports);
    const from = (name: string): unknown => {
      if (name === 'server-only' || name.endsWith('.module.css')) return {};
      if (name === 'next/navigation') return { notFound: () => { throw denied; } };
      if (name === 'next/headers') return { headers: async () => new Headers({origin:'http://127.0.0.1:8080'}) };
      if (name === 'next/link') return ({ children, href }: { children?: ReactNode; href: string }) => createElement('a', { href }, children);
      if (!name.startsWith('.')) return external(name);
      const target = resolve(dirname(file), name);
      if (target === resolve(web, 'lib/auth')) return { sessionToken: async () => token, key: () => Buffer.alloc(32, 19), appOrigin: () => 'http://127.0.0.1:8080' };
      if (target.endsWith('/loans/entry')) return { LibraryLoanHistoryEntry: () => null };
      if (target.endsWith('/reservations/confirmation'))
        return { LibraryReservationConfirmation: (props: { selection: string; cancel: boolean }) => {
          assert.ok(student);
          confirmation.push(props);
          return createElement('p', null, 'Test exact reservation confirmation');
        } };
      return load([target, target + '.ts', target + '.tsx'].find(existsSync) ?? target);
    };
    compileFunction(outputText, ['require', 'module', 'exports', 'fetch', 'process'], { filename: file })(
      from, module, module.exports, fetchFixture, { env: { EDUVERSE_API_ORIGIN: 'http://127.0.0.1:8080' } });
    return module.exports;
  }
  const render = (route: string, query: Record<string, string> = {}) => {
    const { default: Page } = load(resolve(web, 'app/workspace/[schoolId]', route, 'page.tsx')) as {
      default: (input: { params: Promise<{ schoolId: string }>; searchParams: Promise<Record<string, string>> }) => Promise<ReactNode>;
    };
    return Page({ params: Promise.resolve({ schoolId: school }), searchParams: Promise.resolve(query) }).then(renderToStaticMarkup);
  };
  const submit = (selection:string) => {
    const {applyMemberLibraryReservation}=load(resolve(web,'app/workspace/[schoolId]/my-library/reservations/actions.ts')) as
      typeof import('../app/workspace/[schoolId]/my-library/reservations/actions.ts');
    return applyMemberLibraryReservation({school,selection,confirmed:true});
  };
  return { reads, writes, render, confirmation, submit, loseCancel: () => { loseCancellation=true; },
    retireLastCopy: () => { copies = 0; }, withdraw: () => { withdrawn = true; },
    denyCatalogue: () => { catalogAllowed = false; }, disableReservations: () => { enabled = false; },
    history: (reply?:typeof reservationReply) => { reservationReply=reply??((rows)=>Response.json(rows)); },
    revoke: () => { current = false; }, switchSession: () => { token = 'different-fictional-session'; } };
}

function link(html: string, name: string) {
  const tag = [...html.matchAll(/<a ([^>]+)>([^<]+)<\/a>/g)].find(([, attrs, label]) =>
    label === name || attrs.includes('aria-label="' + name + '"'));
  const href = tag?.[1]?.match(/href="([^"]+)"/)?.[1];
  assert.ok(href, 'missing link ' + name);
  return new URL(href.replaceAll('&amp;', '&'), 'https://fixture.example.test');
}
const query = (url: URL) => Object.fromEntries(url.searchParams);
const reservations = 'my-library/reservations';

test('linked-child reservation history returns to the authorized child chooser page, not the start', async () => {
  const f = fixture();
  const start = await f.render('my-children');
  const later = link(start, 'Next page');
  assert.deepEqual(query(later), { after });
  const pick = await f.render('my-children', query(later));
  const chosen = link(pick, 'View library reservations for ' + selected.displayName);
  const history = await f.render(reservations, query(chosen));
  assert.match(history, /Fictional held edition/);
  assert.doesNotMatch(history, /Fictional child 25|Review cancellation|Confirm reservation/);
  const back = link(history, 'Choose another linked child');
  assert.equal(back.pathname, workspace + '/my-children');
  assert.deepEqual(query(back), { after });
  assert.equal(link(history, 'Back to library catalogue').pathname, workspace + '/my-library');
  const nextPick = await f.render('my-children', query(back));
  assert.match(nextPick, /Fictional child 25/);
  assert.doesNotMatch(nextPick, /Fictional child 1</);
  assert.deepEqual(query(link(nextPick, 'First page')), {});
  assert.equal(f.reads.filter((request) => request === exactHistory).length, 1);

  f.revoke();
  await assert.rejects(f.render(reservations, query(chosen)), denied);
  f.switchSession();
  await assert.rejects(f.render(reservations, query(chosen)), denied);
  assert.equal(f.reads.filter((request) => request === exactHistory).length, 1);
});

test('the existing catalogue review becomes safely read-only if the last copy is retired before selection', async () => {
  const f = fixture({ student: true });
  const catalogue = await f.render('my-library', bookSearch);
  const review = link(catalogue, 'Review reservation for ' + book.title);
  assert.equal(review.pathname, workspace + '/my-library/reservations');
  assert.deepEqual([...review.searchParams.keys()], ['selection']);
  assert.doesNotMatch(review.search, new RegExp(book.cursor));
  assert.equal(f.confirmation.length, 0);
  f.retireLastCopy();
  f.reads.length = 0;
  const unavailable = await f.render(reservations, query(review));
  assert.match(unavailable, /This title cannot be reserved right now/);
  assert.match(unavailable, /Fictional exact edition/);
  assert.match(unavailable, /There are no active copies of this title/);
  assert.doesNotMatch(unavailable, /Test exact reservation confirmation|Confirm reservation|Review exact reservation|Reservation recorded/);
  assert.equal(f.confirmation.length, 0);
  assert.deepEqual(f.reads, [membership, capabilities, catalogueRead]);
  const back = link(unavailable, 'Back to library catalogue');
  assert.equal(back.pathname, workspace + '/my-library');
  assert.deepEqual(query(back), bookSearch);
  const returned = await f.render('my-library', query(back));
  assert.match(returned, /Fictional exact edition/);
  assert.doesNotMatch(returned, /Review reservation/);
});

test('fresh active-copy review still confirms only the exact title, while absent or denied targets stay denied', async () => {
  for (const transition of ['withdraw', 'denyCatalogue', 'disableReservations'] as const) {
    const f = fixture({ student: true });
    const review = query(link(await f.render('my-library', bookSearch), 'Review reservation for ' + book.title));
    assert.match(await f.render(reservations, review), /Review exact reservation/);
    assert.equal(f.confirmation.length, 1);
    assert.equal(f.confirmation[0]!.cancel, false);
    f[transition]();
    f.reads.length = 0;
    await assert.rejects(f.render(reservations, review), denied);
    assert.equal(f.confirmation.length, 1);
    assert.deepEqual(f.reads, transition === 'disableReservations' ? [membership, capabilities] : [membership, capabilities, catalogueRead]);
  }
});


test('an acknowledged cancellation returns to the verified history page containing the exact terminal reservation',async()=>{
  const f=fixture({student:true});
  const own=link(await f.render(reservations),'View my reservations');
  const later=link(await f.render(reservations,query(own)),'Next page');
  const second=await f.render(reservations,query(later));
  assert.match(second,/Fictional own reservation 25/);
  const review=await f.render(reservations,query(link(second,'Review cancellation')));
  assert.match(review,/Fictional own reservation 25/);
  assert.equal(f.confirmation.length,1);
  assert.deepEqual(f.writes,[]);
  const result=await f.submit(f.confirmation[0]!.selection);
  assert.equal(result.kind,'saved');
  const target=new URL(result.url,'https://fixture.example.test');
  assert.equal(target.pathname,workspace+'/my-library/reservations');
  assert.deepEqual([...target.searchParams.keys()],['selection']);
  assert.ok(!target.search.includes(ownerLast.id)&&!target.search.includes(ownerRows[23]!.id));
  const back=await openLibraryReservation(Buffer.alloc(32,19),target.searchParams.get('selection')!,'fictional-family-session',school);
  assert.deepEqual(back,{kind:'self',after:ownerRows[23]!.id});
  const terminal=await f.render(reservations,query(target));
  assert.match(terminal,/Fictional own reservation 25/);
  assert.match(terminal,/<dd>Cancelled<[/]dd>/);
  assert.doesNotMatch(terminal,/Review cancellation|Fictional own reservation 1<[/]/);
  assert.deepEqual(f.writes,[{path:cancelPath,body:'{"expectedRevision":0}'}]);
  assert.equal(f.reads.at(-1),ownerHistory+'?limit=25&after='+ownerRows[23]!.id);
  f.disableReservations();
  await assert.rejects(f.render(reservations,query(target)),denied);
});

test('an uncertain cancellation returns no confirmed target and no second operation',async()=>{
  const f=fixture({student:true});
  const reach=await sealLibraryReservation(Buffer.alloc(32,19),'fictional-family-session',school,{
    kind:'cancel',book:ownerLast.bookId,reservation:ownerLast.id,revision:0,after:ownerRows[23]!.id,
  });
  const view=await f.render(reservations,{selection:reach});
  const existingBack=link(view,'Back to current reservations');
  f.loseCancel();
  const response=await f.submit(f.confirmation[0]!.selection);
  assert.equal(response.kind,'denied');
  assert.ok(!Object.hasOwn(response,'url'));
  assert.match(await f.render(reservations,query(existingBack)),/<dd>Cancelled<[/]dd>/);
  assert.deepEqual(f.writes,[{path:cancelPath,body:'{"expectedRevision":0}'}]);
});

test('incomplete own reservation history and cancellation review require the same sealed read before showing any row',async()=>{
  const f=fixture({student:true});
  const own=link(await f.render(reservations),'View my reservations');
  const pageTwo=link(await f.render(reservations,query(own)),'Next page');
  const confirm=link(await f.render(reservations,query(pageTwo)),'Review cancellation');
  const read=ownerHistory+'?limit=25&after='+ownerRows[23]!.id;
  const faults=[
    () => Response.json([],{status:206}),
    (rows:unknown[]) => Response.json(rows,{status:202}),
    (rows:unknown[]) => Response.json(rows,{headers:{'Content-Range':'items 0-0/2'}}),
    (rows:unknown[]) => Response.json(rows,{headers:{'Content-Type':'text/plain'}}),
    () => new Response('{',{headers:{'Content-Type':'application/json'}}),
    () => Response.json([{...ownerLast,position:-4}]),
    () => Response.json([ownerRows[23]]),
    () => new Response(null,{status:503}),
    () => { throw new DOMException('Synthetic reservation timeout','TimeoutError'); },
  ];
  for(const fault of faults){
    f.history(fault);
    for(const source of [pageTwo,confirm]){
      f.reads.length=0;
      const uncertain=await f.render(reservations,query(source));
      assert.match(uncertain,/This reservation history page could not be verified/);
      assert.doesNotMatch(uncertain,/No reservations are recorded|Fictional own reservation|Current queue position|Review cancellation|Test exact reservation confirmation|can no longer be cancelled|Next page/);
      const retry=link(uncertain,'Retry this reservation page');
      assert.equal(retry.href,source.href);
      assert.equal(f.confirmation.length,0);
      assert.deepEqual(f.reads,[membership,capabilities,read]);
      assert.deepEqual(f.writes,[]);
    }
  }
  f.history();
  f.reads.length=0;
  assert.match(await f.render(reservations,query(pageTwo)),/Fictional own reservation 25/);
  assert.match(await f.render(reservations,query(confirm)),/Test exact reservation confirmation/);
  assert.deepEqual(f.reads,[membership,capabilities,read,membership,capabilities,read]);
  assert.equal(f.confirmation.length,1);
  assert.deepEqual(f.writes,[]);
  f.history(()=>Response.json([]));
  assert.match(await f.render(reservations,query(pageTwo)),/No reservations are recorded on this page/);
  f.history(()=>new Response(null,{status:403}));
  await assert.rejects(f.render(reservations,query(pageTwo)),denied);
});

test('a linked child reservation interruption retries only the same child selection and rechecks a revoked link',async()=>{
  const f=fixture();
  const later=link(await f.render('my-children'),'Next page');
  const pick=await f.render('my-children',query(later));
  const source=link(pick,'View library reservations for '+selected.displayName);
  const childRead=api+'/my-children?limit=25&after='+after;
  f.history((rows)=>Response.json(rows,{status:206}));
  f.reads.length=0;
  const neutral=await f.render(reservations,query(source));
  assert.match(neutral,/This reservation history page could not be verified/);
  assert.doesNotMatch(neutral,/Fictional held edition|Current queue position|Review cancellation|No reservations are recorded/);
  const retry=link(neutral,'Retry this reservation page');
  assert.equal(retry.href,source.href);
  assert.deepEqual(query(link(neutral,'Choose another linked child')),{after});
  assert.deepEqual(f.reads,[membership,capabilities,childRead,exactHistory]);
  f.history();
  f.reads.length=0;
  const ready=await f.render(reservations,query(retry));
  assert.match(ready,/Fictional held edition/);
  assert.doesNotMatch(ready,/Review cancellation|Retry this reservation page/);
  assert.deepEqual(f.reads,[membership,capabilities,childRead,exactHistory]);
  f.revoke();
  f.reads.length=0;
  await assert.rejects(f.render(reservations,query(retry)),denied);
  assert.deepEqual(f.reads,[membership,capabilities,childRead]);
  assert.deepEqual(f.writes,[]);
});

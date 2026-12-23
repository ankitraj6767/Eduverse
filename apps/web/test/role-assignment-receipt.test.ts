import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { test } from 'node:test';
import { compileFunction } from 'node:vm';
import ts from 'typescript';
import * as contracts from '../lib/contracts.ts';
import * as attendanceContracts from '../lib/attendance-contracts.ts';
import * as memberContracts from '../lib/member-contracts.ts';
import * as capabilities from '../lib/role-capabilities.ts';

const external = createRequire(import.meta.url);
const origin = 'https://eduverse.example.test';
const apiOrigin = 'https://eduverse-api.example.test';
const token = 'synthetic-role-actor';
const school = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const role = '22a2bc75-3b94-4427-bde4-cc46b70cfd58';
const subject = 'synthetic-active-member';
const schoolPath = '/api/v1/schools/' + school;
const manage = contracts.ROLE_MANAGE_PERMISSION;

function load<T>(path: string, dependencies: Record<string, unknown>, fetchResponse: typeof fetch) {
  const source = new URL(path, import.meta.url);
  const { outputText, diagnostics } = ts.transpileModule(readFileSync(source, 'utf8'), {
    fileName: source.pathname, reportDiagnostics: true,
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, jsx: ts.JsxEmit.ReactJSX },
  });
  assert.deepEqual(diagnostics, []);
  const exports = {} as T;
  compileFunction(outputText, ['require', 'exports', 'fetch', 'process'])((id: string) => {
    assert.ok(Object.hasOwn(dependencies, id), 'Unexpected dependency: ' + id);
    return dependencies[id];
  }, exports, fetchResponse, { env: { EDUVERSE_API_ORIGIN: apiOrigin } });
  return exports;
}

const knownDefinition = { id: role, label: 'Synthetic Directory Reader', permissions: ['students.read'], revision: 7 };
const knownResponse = (body: unknown = knownDefinition) => Response.json(body, { headers: { 'Cache-Control': 'no-store' } });
type FixtureOptions = {
  exact?: (read: number) => Response;
  membership?: (read: number) => Response;
  currentToken?: (read: number) => string;
  save?: () => Response;
};
function fixture(reply: () => Response, permissions = [manage, 'students.read'], browserOrigin = origin, options: FixtureOptions = {}) {
  let exactReads=0,membershipReads=0,tokenReads=0;
  const currentToken=async()=>options.currentToken?.(++tokenReads)??token;
  const calls: Array<{ path: string; method: string; body: string | null }> = [];
  const revalidated: string[] = [];
  const fetchResponse: typeof fetch = async (input, init) => {
    assert.ok(input instanceof URL);
    assert.equal(input.origin, apiOrigin);
    assert.ok(init);
    assert.equal(init.cache, 'no-store');
    assert.equal(init.redirect, 'error');
    assert.equal(new Headers(init.headers).get('authorization'), 'Bearer ' + token);
    const method = init.method ?? 'GET';
    const path = input.pathname;
    const body = init.body == null ? null : String(init.body);
    calls.push({ path, method, body });
    if (path === '/api/v1/me/schools' && method === 'GET') {
      return options.membership?.(++membershipReads) ?? Response.json([{ id: school, slug: 'synthetic-school', displayName: 'Synthetic School', permissions }]);
    }
    if (path === schoolPath + '/roles' && method === 'GET') {
      // The actual capped catalogue omits the known target.
      return Response.json(Array.from({length:200},(_,i)=>({
        id:'a1000000-0000-4000-8000-'+String(i+1).padStart(12,'0'),label:'Other role '+i,permissions:[],revision:0,
      })));
    }
    if (path === schoolPath + '/members' && method === 'GET') {
      return Response.json([{ subject }]);
    }
    if (path === schoolPath + '/roles/' + role && method === 'GET') {
      assert.equal(input.search, '');
      return options.exact?.(++exactReads) ?? knownResponse();
    }
    if (path === schoolPath + '/role-capabilities' && method === 'GET') {
      return Response.json([{ key: 'students.read', groupName: 'Students', label: 'View students' }]);
    }
    if (path === schoolPath + '/roles/' + role && method === 'PUT') {
      assert.deepEqual(JSON.parse(body ?? ''), { label: 'Synthetic changed', permissions: ['students.read'], expectedRevision: 7 });
      assert.ok(options.save);return options.save();
    }
    assert.equal(path, schoolPath + '/roles/' + role + '/members');
    assert.ok(method === 'PUT' || method === 'DELETE');
    assert.deepEqual(JSON.parse(body ?? ''), { subject });
    return reply();
  };
  const api = load<typeof import('../lib/api.ts')>('../lib/api.ts', {
    'server-only': {}, zod: external('zod'), './contracts': contracts,
    './attendance-contracts': attendanceContracts, './member-contracts': memberContracts,
  }, fetchResponse);
  const catalog = load<typeof import('../lib/role-capabilities-api.ts')>('../lib/role-capabilities-api.ts', {
    'server-only': {}, './api': api, './role-capabilities': capabilities,
  }, fetchResponse);
  const exact = load<typeof import('../lib/exact-school-role-api.ts')>('../lib/exact-school-role-api.ts', {
    'server-only': {}, zod: external('zod'), './api': api, './contracts': contracts,
    './auth': { sessionToken:currentToken }, './role-capabilities-api': catalog,
  }, fetchResponse);
  const actions = load<typeof import('../app/workspace/[schoolId]/roles/actions.ts')>(
    '../app/workspace/[schoolId]/roles/actions.ts', {
      'next/cache': { revalidatePath: (path: string) => revalidated.push(path) },
      'next/headers': { headers: async () => new Headers({ origin: browserOrigin }) },
      '../../../../lib/api': api,
      '../../../../lib/auth': { appOrigin: () => origin, sessionToken: currentToken },
      '../../../../lib/contracts': contracts,
      '../../../../lib/role-capabilities': capabilities,
      '../../../../lib/role-capabilities-api': catalog,
      '../../../../lib/exact-school-role-api': exact,
    }, fetchResponse);
  async function assign(operation: 'grant' | 'revoke') {
    const form = new FormData();
    form.set('subject', subject);
    form.set('operation', operation);
    return actions.assignSchoolRole(school, role, form);
  }
  async function save() {
    const form=new FormData();form.set('label','Synthetic changed');form.append('permissions','students.read');form.set('expectedRevision','7');
    return actions.saveRole(school,role,form);
  }
  async function page(edit?: string) {
    const loaded=load<typeof import('../app/workspace/[schoolId]/roles/page.tsx')>('../app/workspace/[schoolId]/roles/page.tsx',{
      'react/jsx-runtime':external('react/jsx-runtime'),
      'next/link':{default:()=>null},
      'next/navigation':{notFound:()=>{throw Error('not-found');},redirect:()=>{throw Error('redirect');}},
      '../../../../lib/api':api,
      '../../../../lib/auth':{sessionToken:currentToken},
      '../../../../lib/member-contracts':memberContracts,
      '../../../../lib/contracts':contracts,
      '../../../../lib/exact-school-role-api':exact,
      '../../../../lib/role-capabilities-api':catalog,
      '../../../../lib/role-capabilities':capabilities,
      '../../../mark':{EduverseMark:()=>null},
      './form':{RoleForm:()=>null},
      './assignment':{RoleAssignment:()=>null},
    },fetchResponse);
    return loaded.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve({edit})});
  }
  return { calls, revalidated, assign, save, exact, page };
}

for (const [operation, method] of [['grant', 'PUT'], ['revoke', 'DELETE']] as const) {
  const expectedCalls = [
    { path: '/api/v1/me/schools', method: 'GET', body: null },
    { path: schoolPath + '/roles/' + role, method: 'GET', body: null },
    { path: schoolPath + '/role-capabilities', method: 'GET', body: null },
    { path: '/api/v1/me/schools', method: 'GET', body: null },
    { path: schoolPath + '/roles/' + role + '/members', method, body: JSON.stringify({ subject }) },
  ];

  test('role ' + operation + ' does not confirm or refresh from a ranged 204', async () => {
    const result = fixture(() => new Response(null, { status: 204, headers: { 'Content-Range': 'bytes 0-4/8' } }));
    assert.deepEqual(await result.assign(operation), {
      kind: 'error', message: 'We could not confirm the change. Check the identity subject before retrying the same action.',
    });
    assert.deepEqual(result.calls, expectedCalls);
    assert.deepEqual(result.revalidated, []);
  });

  test('role ' + operation + ' confirms the native 204, but not other success statuses', async () => {
    const valid = fixture(() => new Response(null, { status: 204 }));
    assert.deepEqual(await valid.assign(operation), {
      kind: 'success', message: operation === 'grant' ? 'The member now has this role.' : 'The member no longer has this role.',
    });
    assert.deepEqual(valid.calls, expectedCalls);
    assert.deepEqual(valid.revalidated, ['/workspace', '/workspace/' + school, '/workspace/' + school + '/roles']);
    for (const status of [200, 202, 206]) {
      const unexpected = fixture(() => new Response(null, { status }));
      assert.equal((await unexpected.assign(operation)).kind, 'error');
      assert.deepEqual(unexpected.calls, expectedCalls);
      assert.deepEqual(unexpected.revalidated, []);
    }
  });
}

test('role receipt cannot change origin or active actor permission checks', async () => {
  const crossOrigin = fixture(() => new Response(null, { status: 204 }), undefined, 'https://other.example.test');
  assert.equal((await crossOrigin.assign('grant')).kind, 'error');
  assert.deepEqual(crossOrigin.calls, []);
  const denied = fixture(() => new Response(null, { status: 204 }), ['students.read']);
  assert.equal((await denied.assign('revoke')).kind, 'error');
  assert.deepEqual(denied.calls, [{ path: '/api/v1/me/schools', method: 'GET', body: null }]);
  assert.deepEqual(denied.revalidated, []);
});

test('known exact role read succeeds beyond catalog cap without listing, rejects path aliases', async () => {
  const f=fixture(()=>new Response(null,{status:204}));
  assert.deepEqual(await f.exact.exactSchoolRole(token,school,role),knownDefinition);
  for(const invalid of [role.toUpperCase(),role+'\n','00000000-0000-0000-0000-000000000000']){
    await assert.rejects(()=>f.exact.exactSchoolRole(token,school,invalid));
  }
  assert.deepEqual(f.calls,[{path:schoolPath+'/roles/'+role,method:'GET',body:null}]);
});
test('exact manager wire rejects malformed, partial, foreign or forged definitions before any assignment', async () => {
  const malformed=[
    ()=>Response.json(knownDefinition),
    ()=>knownResponse({...knownDefinition,id:school}),
    ()=>knownResponse({...knownDefinition,subject}),
    ()=>knownResponse({...knownDefinition,permissions:['students.read','students.read']}),
    ()=>new Response(JSON.stringify(knownDefinition),{status:206,headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
    ()=>new Response(JSON.stringify(knownDefinition).replace('"revision":7','"revision":7,"revision":8'),{headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
    ...['7.0','7e0','9007199254740990.8','-0'].map(value=>()=>new Response(JSON.stringify(knownDefinition).replace('"revision":7','"revision":'+value),{headers:{'Cache-Control':'no-store','Content-Type':'application/json'}})),
    ()=>new Response(JSON.stringify(knownDefinition),{headers:{'Cache-Control':'no-store, public','Content-Type':'application/json'}}),
    ()=>new Response(JSON.stringify(knownDefinition),{headers:{'Cache-Control':'no-store','Content-Type':'application/json','Content-Length':'1'}}),
    ()=>new Response(new Uint8Array([0xff]),{headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
    ()=>new Response('x'.repeat(32769),{headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
  ];
  for(const exact of malformed){
    const f=fixture(()=>new Response(null,{status:204}),undefined,origin,{exact});
    assert.equal((await f.assign('grant')).kind,'error');assert.ok(f.calls.every(c=>c.method==='GET'));
    assert.ok(f.calls.every(c=>c.path!==schoolPath+'/roles'));assert.deepEqual(f.revalidated,[]);
  }
});
test('known role selected definition is not proof of current manager or grantability', async () => {
  const membership = { id:school,slug:'synthetic-school',displayName:'Synthetic School',permissions:[manage,'students.read'] };
  for(const options of [
    {membership:(read:number)=>Response.json(read===1?[membership]:[{...membership,permissions:['students.read']}])},
    {membership:()=>Response.json([membership,membership])},
    {membership:()=>Response.json([membership],{status:206})},
    {currentToken:(read:number)=>read===1?token:'other-session'},
    {exact:()=>knownResponse({...knownDefinition,permissions:['calendar.read']})},
  ]){
    const f=fixture(()=>new Response(null,{status:204}),undefined,origin,options);
    assert.equal((await f.assign('grant')).kind,'error');assert.ok(f.calls.every(c=>c.method==='GET'));assert.deepEqual(f.revalidated,[]);
  }
});
test('role revision uses only exact read before write; 409 resolution distinguishes verified stale from unreadable', async () => {
  for(const [later,kind] of [[()=>knownResponse({...knownDefinition,revision:8}),'conflict'],[()=>knownResponse(),'error'],[()=>Response.json(knownDefinition),'error']] as const){
    const f=fixture(()=>new Response(null,{status:204}),undefined,origin,{exact:read=>read===1?knownResponse():later(),save:()=>new Response(null,{status:409})});
    const result=await f.save();assert.equal(result.kind,kind);
    if(later().headers.get('cache-control')===null)assert.match(result.message??'',/could not verify the current role/i);
    assert.equal(f.calls.filter(c=>c.method==='PUT').length,1);
    assert.equal(f.calls.filter(c=>c.path===schoolPath+'/roles/'+role&&c.method==='GET').length,2);
    assert.ok(f.calls.every(c=>c.path!==schoolPath+'/roles'));assert.deepEqual(f.revalidated,[]);
  }
  const stale=fixture(()=>new Response(null,{status:204}),undefined,origin,{exact:()=>knownResponse({...knownDefinition,revision:8})});
  assert.equal((await stale.save()).kind,'conflict');assert.ok(stale.calls.every(c=>c.method==='GET'));
});

test('selected editor opens known role beyond cap using only exact definition, ordinary catalogue unchanged', async()=>{
  const known=fixture(()=>new Response(null,{status:204}));
  assert.ok(await known.page(role));
  assert.ok(known.calls.every(c=>c.path!==schoolPath+'/roles'&&c.method==='GET'));
  assert.equal(known.calls.filter(c=>c.path===schoolPath+'/roles/'+role).length,1);
  assert.equal(known.calls.filter(c=>c.path===schoolPath+'/members').length,1);
  const list=fixture(()=>new Response(null,{status:204}));
  assert.ok(await list.page());
  assert.equal(list.calls.filter(c=>c.path===schoolPath+'/roles').length,1);
  assert.ok(list.calls.every(c=>c.path!==schoolPath+'/roles/'+role&&c.path!==schoolPath+'/members'&&c.method==='GET'));
});
test('selected editor rejects foreign definition or lost authority before showing members', async()=>{
  const foreign=fixture(()=>new Response(null,{status:204}),undefined,origin,{exact:()=>knownResponse({...knownDefinition,id:school})});
  await assert.rejects(()=>foreign.page(role));assert.ok(foreign.calls.every(c=>c.path!==schoolPath+'/members'));
  const changed=fixture(()=>new Response(null,{status:204}),undefined,origin,{currentToken:read=>read===1?token:'other-session'});
  await assert.rejects(()=>changed.page(role),/not-found/);assert.ok(changed.calls.every(c=>c.path!==schoolPath+'/members'));
  const malformed=fixture(()=>new Response(null,{status:204}));
  await assert.rejects(()=>malformed.page(role+'\n'),/not-found/);assert.deepEqual(malformed.calls,[]);
});

test('session switch during complete membership never issues old bearer exact role or capability GET', async()=>{
  const membership={id:school,slug:'synthetic-school',displayName:'Synthetic School',permissions:[manage,'students.read']};
  for(const action of ['assign','save','page'] as const){
    let actor=token;
    const f=fixture(()=>new Response(null,{status:204}),undefined,origin,{
      currentToken:()=>actor,
      membership:()=>{actor='other-session';return Response.json([membership]);},
    });
    if(action==='page')await assert.rejects(()=>f.page(role),/not-found/);
    else assert.equal((await (action==='save'?f.save():f.assign('grant'))).kind,'error');
    assert.deepEqual(f.calls,[{path:'/api/v1/me/schools',method:'GET',body:null}]);
    assert.deepEqual(f.revalidated,[]);
  }
});
test('session switch during exact read blocks subsequent capability GET and all mutations',async()=>{
  let actor=token;
  const f=fixture(()=>new Response(null,{status:204}),undefined,origin,{
    currentToken:()=>actor,exact:()=>{actor='other-session';return knownResponse();},
  });
  assert.equal((await f.assign('grant')).kind,'error');
  assert.deepEqual(f.calls.map(c=>c.path),['/api/v1/me/schools',schoolPath+'/roles/'+role]);
  assert.deepEqual(f.revalidated,[]);
});
test('409 after session swap never performs old bearer recovery GET or retries PUT',async()=>{
  let actor=token;
  const f=fixture(()=>new Response(null,{status:204}),undefined,origin,{
    currentToken:()=>actor,save:()=>{actor='other-session';return new Response(null,{status:409});},
  });
  const result=await f.save();assert.equal(result.kind,'error');assert.match(result.message??'',/could not verify the current role/i);
  assert.equal(f.calls.filter(c=>c.path===schoolPath+'/roles/'+role&&c.method==='GET').length,1);
  assert.equal(f.calls.filter(c=>c.method==='PUT').length,1);
  assert.equal(f.calls.at(-1)?.method,'PUT');assert.deepEqual(f.revalidated,[]);
});
test('session switch inside 409 recovery membership cannot dispatch old bearer exact read',async()=>{
  let actor=token;
  const membership={id:school,slug:'synthetic-school',displayName:'Synthetic School',permissions:[manage,'students.read']};
  const f=fixture(()=>new Response(null,{status:204}),undefined,origin,{
    currentToken:()=>actor,membership:read=>{if(read===3)actor='other-session';return Response.json([membership]);},
    save:()=>new Response(null,{status:409}),
  });
  const result=await f.save();assert.equal(result.kind,'error');assert.match(result.message??'',/could not verify the current role/i);
  assert.equal(f.calls.filter(c=>c.path===schoolPath+'/roles/'+role&&c.method==='GET').length,1);
  assert.equal(f.calls.filter(c=>c.method==='PUT').length,1);
  assert.equal(f.calls.at(-1)?.path,'/api/v1/me/schools');assert.deepEqual(f.revalidated,[]);
});

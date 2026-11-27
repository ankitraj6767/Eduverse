import assert from 'node:assert/strict';
import {constants} from 'node:fs';
import {lstat, open, realpath} from 'node:fs/promises';
import {Agent, request} from 'node:http';
import {connect} from 'node:net';
import {dirname, resolve} from 'node:path';
import {test} from 'node:test';
import {isDeepStrictEqual} from 'node:util';

const cedar = 'ab100000-0000-4000-8000-000000000001';
const willow = 'ab100000-0000-4000-8000-000000000002';
const school = id => '/api/v1/schools/' + id;
const catalog = id => school(id) + '/campuses';
const transport = school(cedar) + '/transport/routes/ae120000-0000-4000-8002-000000000001';
const publicSchool = '/api/v1/public/schools/cedar-school';
const slots = {admin:'registrar',reader:'reviewer',manager:'publisher',willow:'guardian',transport:'student'};
const uuid = /^[a-f\d]{8}(?:-[a-f\d]{4}){3}-[a-f\d]{12}$/;
const post = (code, label) => ({method:'POST', body:{code,label}});
const put = body => ({method:'PUT',body});
const campusRow = (id, code, label, state, revision) => ({id,code,label,state,revision});
const same = (actual, expected, stage = 'exact synthetic response projection') =>
  assert.ok(isDeepStrictEqual(actual,expected),stage);

class Direct extends Agent {
  createConnection() {
    return connect({host:'127.0.0.1',port:8080,family:4,autoSelectFamily:false});
  }
}

async function loadTokens() {
  try {
    if (!process.getuid || process.getuid() === 0) throw new Error();
    const env = process.env.EDUVERSE_SMOKE_CAMPUS_DIRECTORY_FIXTURE;
    if (!env || resolve(env) !== env || await realpath(env) !== env) throw new Error();
    const parent = dirname(env), dir = await lstat(parent);
    if (!dir.isDirectory() || dir.uid !== process.getuid() || (dir.mode & 0o777) !== 0o700 ||
        await realpath(parent) !== parent) throw new Error();
    const file = await open(env, constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
    try {
      const s = await file.stat();
      if (!s.isFile() || s.uid !== process.getuid() || (s.mode & 0o777) !== 0o600 ||
          s.size < 100 || s.size > 80000) throw new Error();
      const bytes = Buffer.alloc(s.size + 1), {bytesRead} = await file.read(bytes, 0, bytes.length, 0);
      if (bytesRead !== s.size) throw new Error();
      const {tokens} = JSON.parse(bytes.subarray(0,bytesRead).toString('ascii'));
      const scoped = {}, subjects = new Set();
      const now = Math.floor(Date.now()/1000);
      for (const [label,slot] of Object.entries(slots)) {
        const jwt = tokens[slot];
        if (typeof jwt !== 'string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(jwt)) throw new Error();
        const c = JSON.parse(Buffer.from(jwt.split('.')[1], 'base64url'));
        if (typeof c.sub !== 'string' || c.sub.length !== 36 || !uuid.test(c.sub) || subjects.has(c.sub) ||
            c.iss !== 'http://localhost:8081/realms/eduverse' ||
            !(c.aud === 'eduverse-api' || Array.isArray(c.aud) && c.aud.includes('eduverse-api')) ||
            typeof c.email !== 'string' || !c.email.endsWith('@example.test') || c.email_verified !== true ||
            !Number.isSafeInteger(c.iat) || !Number.isSafeInteger(c.exp) ||
            c.iat < now-300 || c.iat > now+5 || c.exp < now+30 ||
            c.exp <= c.iat || c.exp-c.iat > 300) throw new Error();
        subjects.add(c.sub);
        scoped[label] = jwt;
      }
      return {tokens:scoped,subjects};
    } finally { await file.close(); }
  } catch {
    throw new Error('Refused invalid disposable campus signer input.');
  }
}

function direct(path, method, bearer, payload) {
  if (!path.startsWith('/api/v1/') || path.includes('\\') || !['GET','POST','PUT'].includes(method)) {
    throw new Error('Refused unexpected fixture request.');
  }
  const agent = new Direct({keepAlive:false});
  return new Promise((accept,reject) => {
    const fail = () => reject(new Error('Disposable loopback request failed.'));
    const req = request({hostname:'127.0.0.1',port:8080,method,path,agent,maxHeaderSize:8192,
      signal:AbortSignal.timeout(8000),headers:{Accept:'application/json','Cache-Control':'no-store',
        ...(bearer ? {Authorization:'Bearer '+bearer} : {}),
        ...(payload == null ? {} : {'Content-Type':'application/json','Content-Length':Buffer.byteLength(payload)})}}, res => {
      const chunks=[];
      let size=0;
      res.on('error',fail);
      res.on('aborted',fail);
      res.on('data', chunk => {
        size += chunk.length;
        if (size > 65536) { fail(); res.destroy(); }
        else chunks.push(chunk);
      });
      res.on('end', () => {
        if (!res.complete) return fail();
        accept({status:res.statusCode,cache:res.headers['cache-control'],text:Buffer.concat(chunks).toString('utf8')});
      });
    });
    req.on('error',fail);
    req.end(payload);
  }).finally(() => agent.destroy());
}

test('signed school campus opt-in is catalogue-only with exact scoped terminal lifecycle', {timeout:75000}, async () => {
  for (const option of ['NODE_OPTIONS','NODE_DEBUG','NODE_DEBUG_NATIVE','NODE_V8_COVERAGE']) {
    assert.ok(!process.env[option], 'disable instrumented Node execution for signed fixture');
  }
  const {tokens,subjects} = await loadTokens();
  const A = catalog(cedar), B = catalog(willow);
  async function call(actor, path, expected, {method='GET',body,raw}={}) {
    const r = await direct(path,method,actor == null ? null : tokens[actor],raw ?? (body ? JSON.stringify(body) : null));
    assert.ok([expected].flat().includes(r.status),
      (actor ?? 'anonymous')+' '+method+' '+(path.startsWith('/api/v1/public/')?'public':'private')+' expected '+expected+' received '+r.status);
    assert.ok(!Object.values(tokens).some(value=>r.text.includes(value)),'no signer echoed in response');
    const campusPath = path.startsWith(A) || path.startsWith(B);
    if (campusPath) {
      if (r.status < 400) {
        assert.ok(r.cache?.split(',').some(v=>v.trim().toLowerCase()==='no-store'),'private no-store');
      }
      assert.ok(![...subjects].some(s=>r.text.includes(s)),'no actor identity');
    }
    let json;
    if (r.status < 300) {
      try { json=JSON.parse(r.text); } catch { throw new Error('Malformed synthetic JSON.'); }
    } else if (campusPath) {
      assert.ok(!/Café|North Hall|South Annex|Willow Hall|CAMPUS_QA|SITE_CONTROL/.test(r.text),'no catalogue disclosure on denial');
    }
    return {status:r.status,json};
  }
  async function body(...args) { return (await call(...args)).json; }
  function receipt(row,rev) {
    assert.ok(row && typeof row.id === 'string' && row.id.length === 36 && uuid.test(row.id),'exact generated campus identifier');
    same(Object.keys(row).sort(), ['id','revision']);
    assert.ok(row.revision === rev,'exact receipt revision');
    return row.id;
  }
  async function moduleState(id, enabled, revision) {
    const rows = await body('admin', school(id)+'/modules', 200);
    assert.ok(Array.isArray(rows),'module projection is an array');
    same(rows.find(m=>m?.key==='campuses'), {key:'campuses',enabled,revision},'exact module revision and state');
  }
  async function toggle(id, enabled, expectedRevision) {
    same(await body('admin', school(id)+'/modules/campuses', 200, put({enabled,expectedRevision})),
      {key:'campuses',enabled,revision:expectedRevision+1});
  }

  const beforePublic = await body(null,publicSchool,200);
  const beforeTransport = await body('transport',transport,200);
  assert.ok(beforeTransport?.route?.code === 'ROUTE_QA','real unrelated transport control exists');
  await call('reader',school(cedar)+'/academic-years',403);
  for (const id of [cedar,willow]) await moduleState(id,false,0);
  await call(null,A+'/capabilities',401);
  await call('reader',A+'/capabilities',403);
  await call('reader',A,403);
  await call('manager',A,403,post('CAMPUS_QA','North Hall'));
  await call('willow',B+'/capabilities',403);
  await call('reader',school(cedar)+'/modules/campuses',403,put({enabled:true,expectedRevision:0}));
  await toggle(cedar,true,0);
  await moduleState(willow,false,0);
  await call('willow',B,403);
  await toggle(willow,true,0);

  same(await body('reader',A+'/capabilities',200),{canRead:true,canManage:false});
  same(await body('manager',A+'/capabilities',200),{canRead:false,canManage:true});
  same(await body('willow',B+'/capabilities',200),{canRead:true,canManage:true});
  for (const who of ['admin','transport','willow']) await call(who,A+'/capabilities',403);
  for (const who of ['manager','admin','transport']) await call(who,A,403);
  same(await body('reader',A,200),[]);
  same(await body('willow',B,200),[]);
  await call('reader',A,403,post('UNAUTHORIZED','North Hall'));
  await call('admin',A,403,post('UNAUTHORIZED','North Hall'));
  await call('reader',A+'?limit=101',400);
  await call('reader',A+'?after=not-a-guid',400);
  await call('manager',A,400,post('BAD_LABEL','<em>Rejected</em>'));
  await call('manager',A,400,{method:'POST',raw:'{"code":" A","code":"B","label":"North Hall"}'});

  const contenders=await Promise.all([
    call('manager',A,[201,409],post('  campus_qa  ',' Cafe\u0301 North ')),
    call('manager',A,[201,409],post('CAMPUS_QA','Café North')),
  ]);
  same(contenders.map(x=>x.status).sort(),[201,409]);
  const exact=receipt(contenders.find(x=>x.status===201).json,0);
  const control=receipt(await body('manager',A,201,post('site_control','South Annex')),0);
  const foreign=receipt(await body('willow',B,201,post('campus_qa','Willow Hall')),0);
  assert.ok(new Set([exact,control,foreign]).size===3,'distinct opaque campus IDs');
  same(await body('reader',A+'/'+exact,200),campusRow(exact,'CAMPUS_QA','Café North','ACTIVE',0));
  same(await body('willow',B+'/'+foreign,200),campusRow(foreign,'CAMPUS_QA','Willow Hall','ACTIVE',0));
  const sorted=[exact,control].sort();
  const first=await body('reader',A+'?limit=1',200);
  assert.ok(Array.isArray(first) && first.length===1 && first[0]?.id===sorted[0],'exact first UUID keyset row');
  const next=await body('reader',A+'?limit=1&after='+sorted[0],200);
  assert.ok(Array.isArray(next) && next.length===1 && next[0]?.id===sorted[1],'exact next UUID keyset row');
  same(await body('reader',A+'?limit=1&after='+sorted[1],200),[]);
  await call('manager',A+'/'+exact,403);
  await call('reader',A+'/'+foreign,404);
  await call('manager',A+'/'+foreign+'/label',404,put({label:'North Hall',expectedRevision:0}));
  await call('manager',A+'/'+foreign+'/retirement',404,put({expectedRevision:0}));
  await call('willow',B+'/'+exact,404);
  await call('willow',A+'/'+exact,403);
  await call('reader',B+'/'+foreign,403);

  const label=A+'/'+exact+'/label',retire=A+'/'+exact+'/retirement';
  await call('manager',retire,400,{method:'PUT',raw:'{"expectedRevision":0,"expectedRevision":0}'});
  await call('manager',retire,400,put({expectedRevision:0.5}));
  await call('reader',label,403,put({label:'North Hall',expectedRevision:0}));
  await call('manager',label,409,put({label:'Café North',expectedRevision:1}));
  assert.ok(receipt(await body('manager',label,200,put({label:' Cafe\u0301 North ',expectedRevision:0})),0)===exact,'exact normalized no-op');
  assert.ok(receipt(await body('manager',label,200,put({label:'North Hall',expectedRevision:0})),1)===exact,'exact renamed receipt');
  await call('manager',retire,409,put({expectedRevision:0}));
  assert.ok(receipt(await body('manager',retire,200,put({expectedRevision:1})),2)===exact,'exact retirement receipt');
  await call('manager',retire,409,put({expectedRevision:2}));
  await call('manager',label,409,put({label:'North Hall',expectedRevision:2}));
  await call('manager',A,409,post('campus_qa','North Hall'));
  const retired=campusRow(exact,'CAMPUS_QA','North Hall','RETIRED',2);
  same(await body('reader',A+'/'+exact,200),retired);
  await toggle(cedar,false,1);
  await call('reader',A+'/capabilities',403);
  await call('manager',label,403,put({label:'North Hall',expectedRevision:2}));
  await call('reader',A+'/'+exact,403);
  same(await body('willow',B+'/'+foreign,200),campusRow(foreign,'CAMPUS_QA','Willow Hall','ACTIVE',0));
  await toggle(cedar,true,2);
  same(await body('reader',A+'/'+exact,200),retired);
  await moduleState(cedar,true,3);
  await moduleState(willow,true,1);
  same(await body(null,publicSchool,200),beforePublic,'public school projection unchanged');
  same(await body('transport',transport,200),beforeTransport,'unrelated transport projection unchanged');
  await call('reader',school(cedar)+'/academic-years',403);
  await call(null,publicSchool+'/campuses',[401,403,404]);
});

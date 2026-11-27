import assert from 'node:assert/strict';
import {constants} from 'node:fs';
import {createHash} from 'node:crypto';
import {lstat, open, realpath} from 'node:fs/promises';
import {Agent, request} from 'node:http';
import {connect} from 'node:net';
import {dirname, join, resolve} from 'node:path';
import {test} from 'node:test';
import {isDeepStrictEqual} from 'node:util';

const cedar = 'ab100000-0000-4000-8000-000000000001';
const willow = 'ab100000-0000-4000-8000-000000000002';
const school = id => '/api/v1/schools/' + id;
const catalog = id => school(id) + '/campuses';
const transport = school(cedar) + '/transport/routes/ae110000-0000-4000-8000-000000000001';
const publicSchool = '/api/v1/public/schools/cedar-school';
const slots = {admin:'registrar',target:'reviewer',broad:'publisher',foreign:'guardian',other:'student'};
const uuid = /^[a-f\d]{8}(?:-[a-f\d]{4}){3}-[a-f\d]{12}$/;
const post = body => ({method:'POST',body});
const put = body => ({method:'PUT',body});
const campusA = 'ae140000-0000-4000-8000-000000000001';
const peer = 'ae140000-0000-4000-8000-000000000002';
const campusB = 'ae140000-0000-4000-8000-000000000003';
const opA = 'ae140000-0000-4000-8010-000000000001';
const opB = 'ae140000-0000-4000-8010-000000000002';
const opC = 'ae140000-0000-4000-8010-000000000003';
const fingerprint = /^[a-f0-9]{64}$/;
const digest = value => createHash('sha256').update(JSON.stringify(value)).digest('hex');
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
    const env = process.env.EDUVERSE_SMOKE_CAMPUS_ACCESS_FIXTURE;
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
      const scoped = {}, identities = {}, subjects = new Set();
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
        identities[label] = c.sub;
      }
      return {tokens:scoped,identities,subjects,folder:parent};
    } finally { await file.close(); }
  } catch {
    throw new Error('Refused invalid disposable campus access signer input.');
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

const verifyHash = value => typeof value === 'string' && value.length===64 && fingerprint.test(value);
function handoffShape(data) {
  return data && typeof data==='object' &&
    isDeepStrictEqual(Object.keys(data).sort(),['old','pending','privateBaseline']) &&
    Object.values(data).every(verifyHash);
}
async function handoff(folder,value) {
  const path=join(folder,'campus-access-review-handoff.json');
  try {
    if (value) {
      if (!handoffShape(value)) throw new Error();
      const file=await open(path,constants.O_WRONLY|constants.O_CREAT|constants.O_EXCL|constants.O_NOFOLLOW,0o600);
      try { await file.writeFile(JSON.stringify(value),'ascii'); } finally { await file.close(); }
      return;
    }
    if (await realpath(path)!==path) throw new Error();
    const file=await open(path,constants.O_RDONLY|constants.O_NOFOLLOW|constants.O_NONBLOCK);
    try {
      const s=await file.stat();
      if (!s.isFile()||s.uid!==process.getuid()||(s.mode&0o777)!==0o600||s.size<200||s.size>512) throw new Error();
      const bytes=Buffer.alloc(s.size+1),{bytesRead}=await file.read(bytes,0,bytes.length,0);
      if (bytesRead!==s.size) throw new Error();
      const data=JSON.parse(bytes.subarray(0,bytesRead).toString('ascii'));
      if (!handoffShape(data)) throw new Error();
      return data;
    } finally { await file.close(); }
  } catch { throw new Error('Refused invalid disposable review handoff.'); }
}

test('signed campus scope respects exact reviewed membership epoch', {timeout:75000}, async () => {
  for (const flag of ['NODE_OPTIONS','NODE_DEBUG','NODE_DEBUG_NATIVE','NODE_V8_COVERAGE']) {
    assert.ok(!process.env[flag],'do not instrument signed fixture transport');
  }
  const phase=process.env.EDUVERSE_SMOKE_CAMPUS_ACCESS_PHASE;
  assert.ok(phase==='before' || phase==='after','requires a known two-phase fixture stage');
  const {tokens,identities,subjects,folder}=await loadTokens();
  const A=school(cedar),B=school(willow);
  const scope = (root,id) => root+'/campuses/'+id;
  const assignment = (root,id) => root+'/my-campus-access/'+id;
  const preview = (root,id) => scope(root,id)+'/access-grant-review';
  const grants = (root,id) => scope(root,id)+'/access-grants';
  const revoke = (root,id,op) => grants(root,id)+'/'+op+'/revocation';

  async function call(actor,path,expected,step,{method='GET',body,raw}={}) {
    const result=await direct(path,method,actor?tokens[actor]:null,raw??(body?JSON.stringify(body):null));
    const statuses=Array.isArray(expected)?expected:[expected];
    assert.ok(statuses.includes(result.status),step+': unexpected HTTP '+result.status);
    assert.ok(!Object.values(tokens).some(t=>result.text.includes(t)),step+': no bearer echoed');
    const accessPath=path.includes('/access-grant')||path.includes('/my-campus-access');
    if (accessPath) {
      assert.ok(![...subjects].some(sub=>result.text.includes(sub)),step+': no subject echoed');
      if (result.status<300) assert.ok(result.cache?.split(',').some(v=>v.trim().toLowerCase()==='no-store'),step+': exact no-store');
      if (result.status>=400) {
        assert.ok(!/reviewFingerprint|Epoch Hall|Peer Hall|Willow Hall|[a-f0-9]{64}/.test(result.text),step+': no private detail on denial');
      }
    }
    if (result.status>=300) return {status:result.status};
    try { return {status:result.status,data:JSON.parse(result.text)}; }
    catch { throw new Error(step+': malformed fixture response'); }
  }
  async function data(...args) { return (await call(...args)).data; }
  async function review(op) {
    const value=await data('admin',preview(A,campusA),200,'exact review',post({subject:identities.target,operationId:op}));
    assert.ok(value && isDeepStrictEqual(Object.keys(value),['reviewFingerprint'])&&verifyHash(value.reviewFingerprint),
        'only one canonical opaque fingerprint in review receipt');
    return value.reviewFingerprint;
  }
  const payload=(op,proof,target=identities.target)=>post({subject:target,operationId:op,reviewFingerprint:proof});
  async function issued(op,proof,expected,revoked) {
    same(await data('admin',grants(A,campusA),expected,'exact grant receipt',payload(op,proof)),
      {id:op,revoked},'grant receipt has only exact operation ID and terminal flag');
  }
  async function assigned(expect) {
    const result=await data('target',assignment(A,campusA),expect,'current exact assigned read');
    if(expect===200) same(result,{id:campusA,code:'HALL_EPOCH',label:'Epoch Hall'},'only exact campus label/code/ID');
  }
  async function module(root,key,enabled,revision) {
    same(await data('admin',root+'/modules/'+key,200,'explicit school opt-in',put({enabled,expectedRevision:revision})),
      {key,enabled,revision:revision+1},'exact module state and revision');
  }
  async function boundaries() {
    await call('target',assignment(A,peer),404,'dual-role owner branch never falls back to broad');
    await call('target',assignment(B,campusB),404,'other school needs its own exact assignment');
    await call('foreign',assignment(A,campusA),403,'foreign member cannot inspect Cedar');
    await call('broad',assignment(A,campusA),403,'broad-only capability is not assigned');
    await call('other',assignment(A,campusA),404,'role-only member cannot discover campus access');
    await call('broad',preview(A,campusA),403,'V112 broad role cannot review',post({subject:identities.target,operationId:opB}));
    const routes=[
      A+'/students/ae110000-0000-4000-8002-000000000001',
      A+'/fee-invoices/ae110000-0000-4000-8007-000000000001',
      A+'/exam-sessions/ae110000-0000-4000-8005-000000000001/students/ae110000-0000-4000-8002-000000000001/mark',
      transport
    ];
    for (const path of routes) await call('target',path,403,'no extra domain grant from campus');
    return digest([
      await data(null,publicSchool,200,'anonymous unrelated school profile'),
      await data('target',scope(A,peer),200,'ordinary V112 broad owner view unchanged'),
      ...await Promise.all(routes.map(path=>data('admin',path,200,'authorized private control')))
    ]);
  }

  if (phase==='before') {
    const reviewBody=post({subject:identities.target,operationId:opA});
    await call('admin',preview(A,campusA),403,'campus grants disabled by default',reviewBody);
    await call('target',assignment(A,campusA),403,'assigned mode disabled by default');
    await module(A,'campuses',true,0);
    await call('admin',preview(A,campusA),403,'catalogue alone does not enable grants',reviewBody);
    await call('target',scope(A,peer),200,'existing broad catalogue stays available');
    await module(A,'campus_access',true,0);
    await module(B,'campuses',true,0);
    await module(B,'campus_access',true,0);
    await assigned(404);
    await call('target',preview(A,campusA),403,'target cannot review',reviewBody);
    await call('admin',preview(A,campusA),403,'self-review denied',post({subject:identities.admin,operationId:opA}));
    await call('admin',preview(A,campusA),404,'foreign subject undiscoverable',post({subject:identities.foreign,operationId:opA}));
    const old=await review(opA);
    const pending=await review(opB);  // deliberately never submitted in this generation
    assert.ok(digest(old)!==digest(pending),'distinct operation fingerprints');
    await call('admin',grants(A,peer),409,'different campus cannot use review',payload(opA,old));
    await call('admin',grants(B,campusB),409,'different school cannot use review',payload(opA,old));
    await call('admin',grants(A,campusA),409,'different operation cannot use review',payload(opC,old));
    await call('admin',grants(A,campusA),409,'different eligible subject cannot use review',payload(opA,old,identities.other));
    await call('admin',grants(A,campusA),400,'strict issue body', {
      method:'POST',raw:JSON.stringify({subject:identities.target,operationId:opA,reviewFingerprint:old,extra:true})
    });
    await issued(opA,old,201,false);
    await issued(opA,old,200,false);
    await assigned(200);
    const privateBaseline=await boundaries();
    await handoff(folder,{old,pending,privateBaseline});
  } else {
    const staged=await handoff(folder);
    // At this point there is deliberately no current live grant. Therefore an
    // unrelated open-grant uniqueness conflict cannot mask stale rejection.
    await assigned(404);
    await call('admin',grants(A,campusA),409,'old committed review cannot replay',payload(opA,staged.old));
    const reReviewedOld=await review(opA);
    assert.ok(digest(reReviewedOld)!==digest(staged.old),'opaque epoch rotated');
    await call('admin',grants(A,campusA),409,'old operation cannot bind to new generation',payload(opA,reReviewedOld));
    await call('admin',grants(A,campusA),409,'never-committed old review fails before replacement',payload(opB,staged.pending));

    const fresh=await review(opC);
    await issued(opC,fresh,201,false);
    await issued(opC,fresh,200,false);
    await assigned(200);
    same(await boundaries(),staged.privateBaseline,'unrelated public/private controls match prior digests');
    await call('admin',revoke(A,peer,opC),404,'exact sibling grant cannot be revoked',{method:'PUT'});
    await call('target',revoke(A,campusA,opC),403,'assigned role cannot revoke',{method:'PUT'});
    for(let i=0;i<2;i++) {
      same(await data('admin',revoke(A,campusA,opC),200,'terminal revocation',{method:'PUT'}),
        {id:opC,revoked:true},'terminal exact revocation receipt remains stable');
    }
    await issued(opC,fresh,200,true);
    await assigned(404);
  }
});

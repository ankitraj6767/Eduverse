import assert from 'node:assert/strict';
import {constants} from 'node:fs';
import {lstat, open, realpath} from 'node:fs/promises';
import {dirname, resolve} from 'node:path';
import {Agent, request} from 'node:http';
import {connect} from 'node:net';
import {test} from 'node:test';
import {isDeepStrictEqual} from 'node:util';

const ipv4 = '127.0.0.1';
const apiPort = 8080;
const maxReply = 64 * 1024;
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
// An explicit non-global agent never inherits Node's ambient proxy dispatcher.
// Even socket creation fixes the numeric peer, rather than accepting client options.
class DirectLoopbackAgent extends Agent {
  #port;
  constructor(port) {
    super({keepAlive:false});
    this.#port=port;
  }
  createConnection() {
    return connect({host:ipv4,port:this.#port,family:4,autoSelectFamily:false});
  }
}

async function directHttp(port, method, path, headers, payload, timeout=8_000) {
  if (!Number.isInteger(port) || port<1 || port>65_535 || !/^\/(?!\/)/.test(path))
    throw new Error('Invalid direct loopback request.');
  const agent = new DirectLoopbackAgent(port);
  try {
    return await new Promise((resolve,reject) => {
      const fail=()=>reject(new Error('Direct loopback operation failed.'));
      const req=request({protocol:'http:',hostname:ipv4,port,method,path,headers,agent,
        setHost:true,maxHeaderSize:8192,signal:AbortSignal.timeout(timeout)}, res=>{
        let length=0;
        const chunks=[];
        res.on('error',fail);
        res.on('aborted',fail);
        res.on('data',chunk=>{
          length+=chunk.length;
          if (length>maxReply) {
            fail();
            res.destroy();
            return;
          }
          chunks.push(chunk);
        });
        res.on('end',()=>{
          if (!res.complete) { fail(); return; }
          resolve({status:res.statusCode,cache:res.headers['cache-control'],
            text:Buffer.concat(chunks,length).toString('utf8')});
        });
      });
      req.on('error',fail);
      // No redirect support, even on a 3xx response with a Location header.
      req.end(payload);
    });
  } finally { agent.destroy(); }
}

async function loadPrivateSigners(filename, requested) {
  const limit=65_536;
  try {
    const full=resolve(filename);
    const owner=process.getuid();
    const directory=dirname(full);
    const dir=await lstat(directory);
    if (!dir.isDirectory() || dir.uid!==owner || (dir.mode & 0o077) || await realpath(directory)!==directory)
      throw new Error();
    const file=await open(full,constants.O_RDONLY | constants.O_NOFOLLOW | constants.O_NONBLOCK);
    try {
      const info=await file.stat();
      if (!info.isFile() || info.uid!==owner || (info.mode & 0o077) || info.size<1 || info.size>=limit)
        throw new Error();
      const bytes=Buffer.alloc(limit);
      const {bytesRead}=await file.read(bytes,0,bytes.length,0);
      if (bytesRead!==info.size || (await file.stat()).size!==info.size) throw new Error();
      const parsed=JSON.parse(bytes.subarray(0,bytesRead).toString('utf8'));
      if (!parsed?.tokens || typeof parsed.tokens!=='object' || Array.isArray(parsed.tokens)) throw new Error();
      return Object.fromEntries(requested.map(slot=>[slot,parsed.tokens[slot]]));
    } finally { await file.close(); }
  } catch { throw new Error('A private disposable signed fixture is required.'); }
}

function syntheticClaims(token, now) {
  try {
    if (typeof token!=='string' || !/^[-\w]+\.[-\w]+\.[-\w]+$/.test(token)) throw new Error();
    const claim=JSON.parse(Buffer.from(token.split('.')[1],'base64url').toString('utf8'));
    const allowedIssuer=['http://127.0.0.1:8081/realms/eduverse','http://localhost:8081/realms/eduverse'];
    const audience=Array.isArray(claim?.aud)?claim.aud:[claim?.aud];
    if (typeof claim?.sub!=='string' || !uuid.test(claim.sub) || !allowedIssuer.includes(claim.iss) ||
        !audience.includes('eduverse-api') || !Number.isSafeInteger(claim.iat) || !Number.isSafeInteger(claim.exp) ||
        claim.exp<=now+5 || claim.iat>now+5 || claim.exp<=claim.iat || claim.exp-claim.iat>300 ||
        claim.email_verified!==true || typeof claim.email!=='string' || !claim.email.endsWith('@example.test'))
      throw new Error();
    return claim;
  } catch { throw new Error('Fresh, verified disposable eduverse-api signer required.'); }
}

const slots = Object.freeze({reviewer:'registrar',teacher:'reviewer',publisher:'publisher',guardian:'guardian',learner:'student'});
const cedar='/schools/ab100000-0000-4000-8000-000000000001';
const willow='/schools/ab100000-0000-4000-8000-000000000002';
const exam='afa10000-0000-4000-8005-000000000001';
const learner='afa10000-0000-4000-8006-000000000001';
const peer='afa10000-0000-4000-8006-000000000002';
const mark=cedar+'/exam-sessions/'+exam+'/students/'+learner+'/mark';
const linked=school=>school+'/my-exams/'+exam+'/children/'+learner+'/result';
const own=cedar+'/my-exams/'+exam+'/result';

test('a current exam result withdrawal never falls back to a prior valid released revision', {timeout:75_000}, async () => {
  if (process.env.NODE_DEBUG || process.env.NODE_DEBUG_NATIVE || process.env.NODE_V8_COVERAGE || process.env.NODE_OPTIONS)
    throw new Error('Disable diagnostic output and injected options before the signed fixture.');
  const file=process.env.EDUVERSE_SMOKE_FAMILY_EXAM_REVISION_FIXTURE;
  if (!file) throw new Error('Private disposable signed exam fixture required.');
  const tokens=await loadPrivateSigners(file,Object.values(slots));
  const now=Math.floor(Date.now()/1000);
  const claims=Object.values(tokens).map(token=>syntheticClaims(token,now));
  assert.equal(new Set(claims.map(c=>c.sub)).size,5,'five distinct synthetic signers required');
  const same=(actual,expected,step)=>assert.ok(isDeepStrictEqual(actual,expected),step);

  async function call(actor,method,path,status,step,data) {
    assert.ok(path.startsWith('/schools/')&&!path.includes('://'),'fixed local test path');
    const headers=actor?{Authorization:'Bearer '+tokens[slots[actor]]}:{};
    let payload;
    if (data!==undefined) {
      payload=Buffer.from(JSON.stringify(data),'utf8');
      headers['Content-Type']='application/json';
      headers['Content-Length']=payload.length;
    }
    let result;
    try { result=await directHttp(apiPort,method,'/api/v1'+path,headers,payload); }
    catch { throw new Error(step+': direct request failed'); }
    assert.equal(result.status,status,step);
    if (status>=400) return null;
    if (method==='GET' && path.includes('/my-exams/')) assert.ok(typeof result.cache==='string' &&
      result.cache.split(',').some(d=>d.trim().toLowerCase()==='no-store'),step+': no-store required');
    try { return JSON.parse(result.text); }
    catch { throw new Error(step+': invalid JSON response'); }
  }

  const get=(actor,path,status,step)=>call(actor,'GET',path,status,step);
  const draft=(points,expectedRevision,step)=>call('teacher','PUT',mark,200,step,{status:'SCORED',points,expectedRevision});
  const state=(actor,action,expectedRevision,version,status,step)=>call(actor,'PUT',mark+'/state',status,step,{action,expectedRevision,version});
  const shape=(revision,version,approvedVersion,releasedVersion,points)=>
    ({revision,version,approvedVersion,releasedVersion,status:'SCORED',points,maximumPoints:100,gradeLabel:null});
  const family=(version,points)=>({version,status:'SCORED',points,maximumPoints:100,gradeLabel:null});
  async function reads(expected,step) {
    const status=expected===null?404:200;
    same(await get('guardian',linked(cedar),status,step+' guardian'),expected,step+' exact guardian payload');
    same(await get('learner',own,status,step+' learner'),expected,step+' exact learner payload');
  }

  await get(null,linked(cedar),401,'anonymous family denied');
  await reads(null,'no result before draft');
  same(await draft(71.25,0,'record first mark'),shape(1,1,null,null,71.25),'exact first draft');
  await state('publisher','RELEASE',1,1,409,'cannot release before approval');
  await state('teacher','APPROVE',1,1,403,'assigned mark author cannot approve');
  same(await state('reviewer','APPROVE',1,1,200,'independent first approval'),
    shape(2,1,1,null,71.25),'exact first approval');
  await reads(null,'approved not publicly released');
  same(await state('publisher','RELEASE',2,1,200,'first release'),shape(3,1,1,1,71.25),'exact first release');
  await reads(family(1,71.25),'first exact release');
  await get('guardian',linked(cedar).replace(learner,peer),404,'same-school unlinked peer denied');
  await get('guardian',linked(willow),404,'other school cannot resolve this result');
  await get('guardian',mark,403,'linked family cannot open staff mark');
  await get('guardian',own,404,'guardian cannot read using own route');
  await get('learner',linked(cedar),404,'learner cannot read using guardian route');

  same(await draft(83.5,3,'record second mark'),shape(4,2,null,1,83.5),'correction does not release');
  await reads(family(1,71.25),'first release during correction');
  same(await state('reviewer','APPROVE',4,2,200,'independent correction approval'),
    shape(5,2,2,1,83.5),'approval still retains original delivery');
  await reads(family(1,71.25),'first release during correction approval');
  same(await state('publisher','RELEASE',5,2,200,'exact correction release'),
    shape(6,2,2,2,83.5),'exact corrected release');
  await reads(family(2,83.5),'second exact release');

  await state('reviewer','WITHDRAW',6,2,403,'approval cannot withdraw');
  await state('publisher','WITHDRAW',5,2,409,'stale exact withdrawal denied');
  await reads(family(2,83.5),'denials leave current release available');
  same(await state('publisher','WITHDRAW',6,2,200,'withdraw only the current release'),
    shape(7,2,2,null,83.5),'withdrawal clears live pointer');
  await reads(null,'withdrawn second revision has no historical fallback');
  await state('publisher','WITHDRAW',7,2,409,'cannot withdraw second revision twice');
  await state('publisher','RELEASE',7,2,409,'withdrawn delivered revision cannot reopen');
  await state('publisher','RELEASE',7,1,409,'noncurrent earlier revision cannot reopen');
  await reads(null,'denied replays do not reopen the result');
  same(await get('publisher',mark,200,'authorized mark remains private'),
    shape(7,2,2,null,83.5),'underlying staff mark unchanged by denied replays');
});

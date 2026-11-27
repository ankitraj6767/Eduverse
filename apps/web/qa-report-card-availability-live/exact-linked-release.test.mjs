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
const cedar = '/schools/ab100000-0000-4000-8000-000000000001';
const willow = '/schools/ab100000-0000-4000-8000-000000000002';
const slots = {registrar:'registrar', approver:'reviewer', publisher:'publisher', guardian:'guardian', learner:'student'};
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const year = 'ad940000-0000-4000-8001-000000000001';
const archivedTerm = 'ad940000-0000-4000-8002-000000000001';
const term = 'ae060000-0000-4000-8002-000000000001';
const student = 'ad940000-0000-4000-8004-000000000001';
const peer = 'ad940000-0000-4000-8004-000000000002';
const template = 'ad940000-0000-4000-8005-000000000001';
const markerV1 = 'Synthetic V106 first report';
const markerV2 = 'Synthetic V106 second report';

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

test('exact signed in-app report availability preserves fixed release audience, withdrawal and opt-in epochs', {timeout:75_000}, async () => {
  if (process.env.NODE_DEBUG || process.env.NODE_DEBUG_NATIVE || process.env.NODE_V8_COVERAGE || process.env.NODE_OPTIONS)
    throw new Error('Disable Node debug logging, coverage and injected options before the signed fixture.');
  const originalSigners=process.env.EDUVERSE_SMOKE_REPORT_AVAILABILITY_PRIOR_FIXTURE;
  const lateFile=process.env.EDUVERSE_SMOKE_REPORT_AVAILABILITY_LATE_FIXTURE;
  if (!originalSigners || !lateFile || resolve(originalSigners)===resolve(lateFile))
    throw new Error('Both distinct disposable signer fixtures are required.');
  const prior=await loadPrivateSigners(originalSigners,Object.values(slots));
  const fresh=await loadPrivateSigners(lateFile,['learner']);
  const tokenByActor={late:fresh.learner};
  for (const [actor,slot] of Object.entries(slots)) tokenByActor[actor]=prior[slot];
  const now=Math.floor(Date.now()/1000);
  const claims=Object.fromEntries(Object.entries(tokenByActor).map(([actor,token])=>[actor,syntheticClaims(token,now)]));
  assert.equal(new Set(Object.values(claims).map(claim=>claim.sub)).size,6,'six distinct genuine signers required');
  assert.ok(/^synthetic-v103-learner-[a-f0-9]{12}@example\.test$/.test(claims.late.email) &&
    Object.entries(claims).filter(([actor])=>actor!=='late').every(([,claim])=>claim.email!==claims.late.email),
    'late verified guardian must be a distinct disposable recipient');

  const same=(actual,expected,message)=>assert.ok(isDeepStrictEqual(actual,expected),message);
  // No paths with IDs, bodies, raw replies, signatures, invite material, or subjects are attached to failures.
  async function req(actor, method, path, status, body, {noStore=false, step='exact scope'} = {}) {
    if (!path.startsWith('/')||path.startsWith('//')) throw new Error('Invalid internal acceptance path.');
    const headers={};
    if (actor) headers.Authorization='Bearer '+tokenByActor[actor];
    let payload;
    if (body!==undefined) {
      payload=Buffer.from(JSON.stringify(body),'utf8');
      assert.ok(payload.length<=8192,'bounded synthetic request required');
      headers['Content-Type']='application/json';
      headers['Content-Length']=payload.length;
    }
    let response;
    try{ response=await directHttp(apiPort,method,'/api/v1'+path,headers,payload); }
    catch { throw new Error(step+': local request failed'); }
    assert.equal(response.status,status,step);
    if(noStore) assert.ok(typeof response.cache==='string'&&response.cache.split(',')
      .some(d=>d.trim().toLowerCase()==='no-store'),step+': private receipt requires no-store');
    if(status===204||status>=400) return null;
    try{return JSON.parse(response.text);}catch{throw new Error(step+': invalid JSON receipt');}
  }
  const get=(actor,path,status=200,options)=>req(actor,'GET',path,status,undefined,options);
  const post=(actor,path,body,status=200,options)=>req(actor,'POST',path,status,body,options);
  const put=(actor,path,body,status=200,options)=>req(actor,'PUT',path,status,body,options);
  const signalRoot=school=>school+'/my-report-card-availability';
  const childSignal=(school,child)=>signalRoot(school)+'/children/'+child;
  const termPath=(school,t)=>school+'/academic-years/'+year+'/terms/'+t;
  const archive=termPath(cedar,archivedTerm)+'/my-report-card';
  const own=termPath(cedar,term)+'/my-report-card';
  const linked=own+'/children/'+student;
  const staffCard=termPath(cedar,term)+'/students/'+student+'/report-card';
  const review=staffCard+'/review';
  const modules=cedar+'/modules/report_availability';
  const draft=(revision,teacherRemarks)=>put('registrar',staffCard,{templateId:template,expectedRevision:revision,teacherRemarks},200,
    {noStore:true,step:'draft new exact report revision'});
  const change=(actor,action,version,r,status=200)=>put(actor,review,{action,version,expectedReviewRevision:r},status,
    {noStore:status===200,step:actor+' exact '+action+' '+version});
  const opt=(enabled,expectedRevision)=>put('registrar',modules,{enabled,expectedRevision},200,{step:'exact availability opt-in'});
  const linkedFamily=(actor,path,status=200)=>get(actor,path,status,{noStore:status===200,step:actor+' exact family report'});
  async function signals(actor,path,versions,status=200) {
    const body=await get(actor,path,status,{noStore:status===200,step:actor+' exact availability'});
    if (status===200) same(body,versions.map(version=>({yearId:year,termId:term,version})),
      'availability must contain only approved current year/term/version references');
  }
  const checkReview=(response,reviewRevision,approvedVersion,releasedVersion)=>same(response.review,
    {reviewRevision,approvedVersion,releasedVersion},'exact unchanged staff review projection');

  await signals(null,signalRoot(cedar),[],401);
  await signals('publisher',signalRoot(cedar),[],404);
  await signals('late',childSignal(cedar,student),[],404);
  await signals('late',childSignal(cedar,peer),[]);
  await signals('late',childSignal(willow,student),[],404);
  await signals('guardian',childSignal(cedar,peer),[],404);
  await signals('guardian',signalRoot(cedar),[],404);
  await signals('learner',signalRoot(cedar),[]); // Disabled by default; actual archived report is available.
  await signals('guardian',childSignal(cedar,student),[]);
  const archived=await linkedFamily('learner',archive);
  assert.ok(archived.version===1&&archived.teacherRemarks==='Synthetic attendance proof',
    'unchanged separate V94 archival version is the negative baseline');
  await linkedFamily('learner',own,404);
  const first=await draft(0,markerV1);
  assert.ok(uuid.test(first.id)&&first.version===1&&first.cardRevision===1,'one fresh report card, not archived V94');
  const on=await opt(true,0);
  same(on,{key:'report_availability',enabled:true,revision:1},'exact first opt-in epoch');
  await signals('learner',signalRoot(cedar),[]); // Opt-in never backfills the separate archived card.
  checkReview(await change('approver','APPROVE',1,0),1,1,null);
  await signals('guardian',childSignal(cedar,student),[]);
  await linkedFamily('guardian',linked,404);
  await change('publisher','RELEASE',1,0,409);
  checkReview(await change('publisher','RELEASE',1,1),2,1,1);
  await signals('guardian',childSignal(cedar,student),[1]);
  await signals('learner',signalRoot(cedar),[1]);
  await signals('guardian',childSignal(cedar,student),[1]); // Repeated read is stateless.
  const firstReport=await linkedFamily('learner',own);
  assert.ok(firstReport.version===1&&firstReport.teacherRemarks===markerV1,'separate exact report open');
  same(await linkedFamily('guardian',linked),firstReport,'guardian sees exact report only by existing route');

  const invites=cedar+'/students/'+student+'/guardian-invites';
  const redeem=cedar+'/member-invites/redeem';
  const invitation=await post('registrar',invites,{email:claims.late.email},201,
    {noStore:true,step:'exact late linked guardian invite'});
  assert.ok(invitation&&Object.keys(invitation).sort().join(',')==='expiresAt,id,token'&&
    typeof invitation.token==='string'&&/^[A-Za-z0-9_-]{43}$/.test(invitation.token),'synthetic one-time invite receipt');
  await post('late',redeem,{token:invitation.token},204,{step:'manual late guardian redemption within disposable stack'});
  await signals('late',childSignal(cedar,student),[]); // Now authorized exact child, but not fixed v1 audience.
  same(await linkedFamily('late',linked),firstReport,'late link opens separately authorized legacy report');
  await signals('late',childSignal(cedar,peer),[]);

  checkReview(await change('publisher','WITHDRAW',1,2),3,1,null);
  await signals('learner',signalRoot(cedar),[]);
  await signals('guardian',childSignal(cedar,student),[]);
  await linkedFamily('learner',own,404);
  checkReview(await change('publisher','RELEASE',1,3),4,1,1);
  same(await linkedFamily('learner',own),firstReport,'same original report version remains readable');
  await signals('learner',signalRoot(cedar),[]);
  await signals('guardian',childSignal(cedar,student),[]);
  await signals('late',childSignal(cedar,student),[]);

  const second=await draft(1,markerV2);
  assert.ok(second.id===first.id&&second.version===2&&second.cardRevision===2,'fresh second revision of exact test card');
  checkReview(await change('approver','APPROVE',2,4),5,2,1);
  await signals('late',childSignal(cedar,student),[]);
  same(await linkedFamily('learner',own),firstReport,'draft and review cannot expose v2');
  checkReview(await change('publisher','RELEASE',2,5),6,2,2);
  await signals('learner',signalRoot(cedar),[2]);
  await signals('guardian',childSignal(cedar,student),[2]);
  await signals('late',childSignal(cedar,student),[2]);
  await signals('late',childSignal(cedar,peer),[]);
  const secondReport=await linkedFamily('learner',own);
  assert.ok(secondReport.version===2&&secondReport.teacherRemarks===markerV2,'opened exact second release');

  await req('registrar','DELETE',cedar+'/students/'+student+'/guardians',204,{subject:claims.guardian.sub},
    {step:'exact existing guardian revoked'});
  await signals('guardian',childSignal(cedar,student),[],404);
  await linkedFamily('guardian',linked,404);
  await signals('learner',signalRoot(cedar),[2]);
  await signals('late',childSignal(cedar,student),[2]);
  const off=await opt(false,1);
  same(off,{key:'report_availability',enabled:false,revision:2},'exact pause');
  await signals('learner',signalRoot(cedar),[]);
  await signals('late',childSignal(cedar,student),[]);
  same(await linkedFamily('late',linked),secondReport,'turning off availability does not affect exact report');
  const resumed=await opt(true,2);
  same(resumed,{key:'report_availability',enabled:true,revision:3},'new opt-in must not revive old events');
  await signals('learner',signalRoot(cedar),[]);
  await signals('late',childSignal(cedar,student),[]);
  await signals('guardian',childSignal(cedar,student),[],404);
  same(await linkedFamily('learner',own),secondReport,'opt-in epoch never changes actual report release');
  same(await linkedFamily('learner',archive),archived,'archival report remains unchanged and unannounced');
});

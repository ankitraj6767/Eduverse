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
const form = '/public/schools/cedar-school/admission-forms/qa-admission-invoice';
const slots = {registrar:'registrar', teacher:'reviewer', finance:'publisher', guardian:'guardian', wrong:'student'};
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const year = 'ae010000-0000-4000-8001-000000000001';
const cls = 'ae010000-0000-4000-8002-000000000001';
const sibling = 'ae010000-0000-4000-8003-000000000001';
const siblingInvoice = 'ae010000-0000-4000-8005-000000000001';
const willowInvoice = 'ae010000-0000-4000-8005-000000000002';
const studentNumber = 'QA-V101-NEW-LEARNER';
const targetYear = 'ae020000-0000-4000-8001-000000000001';
const targetClass = 'ae020000-0000-4000-8002-000000000001';
const unassignedClass = 'ae020000-0000-4000-8002-000000000002';
const day = '2026-11-20';
const term = 'ae030000-0000-4000-8001-000000000001';
const subject = 'ae030000-0000-4000-8002-000000000001';
const due = '2027-09-25';
const title = 'Synthetic V103 retained-source homework';
const instructions = 'Synthetic source-class exercise.';
const answer = 'Synthetic linked learner answer.';

// Same disposable stack, after frozen V101 and V102 owner audits. Use the same
// direct transport without importing/re-running or editing either baseline.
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

test('after promotion a separately verified exact enrolled learner submits one retained-source assignment before its deadline', {timeout:75_000}, async () => {
  if (process.env.NODE_DEBUG || process.env.NODE_DEBUG_NATIVE || process.env.NODE_V8_COVERAGE || process.env.NODE_OPTIONS)
    throw new Error('Disable Node debug logging, coverage and injected options before the signed fixture.');
  const baseline=process.env.EDUVERSE_SMOKE_ADMISSION_HOMEWORK_PRIOR_FIXTURE;
  const learnerFile=process.env.EDUVERSE_SMOKE_ADMISSION_HOMEWORK_LEARNER_FIXTURE;
  if (!baseline || !learnerFile || resolve(baseline)===resolve(learnerFile))
    throw new Error('Both distinct disposable signer fixtures are required.');
  const prior=await loadPrivateSigners(baseline,Object.values(slots));
  const fresh=await loadPrivateSigners(learnerFile,['learner']);
  const tokenByActor={learner:fresh.learner};
  for (const [actor,slot] of Object.entries(slots)) tokenByActor[actor]=prior[slot];
  const now=Math.floor(Date.now()/1000);
  const claims=Object.fromEntries(Object.entries(tokenByActor).map(([actor,token])=>[actor,syntheticClaims(token,now)]));
  assert.equal(new Set(Object.values(claims).map(claim=>claim.sub)).size,6,'six distinct genuine signers required');
  assert.ok(/^synthetic-v103-learner-[a-f0-9]{12}@example\.test$/.test(claims.learner.email) &&
    Object.entries(claims).filter(([actor])=>actor!=='learner').every(([,claim])=>claim.email!==claims.learner.email),
    'new verified learner must be a distinct disposable recipient');

  const north = new Intl.DateTimeFormat('en-CA',{timeZone:'Asia/Kolkata',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts();
  const schoolDate=['year','month','day'].map(key=>north.find(part=>part.type===key)?.value).join('-');
  assert.ok(/^\d{4}-\d{2}-\d{2}$/.test(schoolDate)&&schoolDate<=due,'synthetic source assignment deadline must still be open');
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
  const issuedFor=(school,id)=>school+'/my-fee-invoices/'+id;
  const attendanceFor=(school,child)=>school+'/my-attendance/children/'+child+'?from='+day+'&to='+day;
  function exactUUID(value,reason){assert.ok(typeof value==='string'&&uuid.test(value),reason);return value;}

  const receipt=await get('guardian',form+'/my-application',200,{step:'prior own application'});
  assert.ok(receipt?.outcome==='ADMITTED'&&/^APP-[A-F0-9]{32}$/.test(receipt.reference),'V101 private receipt required');
  const cases=await get('registrar',cedar+'/admission-cases?limit=5');
  assert.equal(cases.length,1,'one previous V101 case');
  const priorCase=cases.find(c=>c.reference===receipt.reference);
  assert.ok(priorCase?.outcome==='ADMITTED'&&priorCase.revision===2,'exact previously admitted case required');
  const caseId=exactUUID(priorCase.id,'persisted fixture case missing');
  const enrollment=await get('registrar',cedar+'/admission-cases/'+caseId+'/enrollment',200,{step:'prior exact enrollment'});
  const learner=exactUUID(enrollment.studentId,'existing enrolled learner missing');
  assert.ok(learner!==sibling&&enrollment.caseId===caseId&&enrollment.studentNumber===studentNumber,
    'V101 enrollment could not be established');
  const placements=cedar+'/students/'+learner+'/placements';
  const priorPlacements=await get('registrar',placements);
  same(priorPlacements.map(p=>[p.yearId,p.classId]),[[targetYear,targetClass],[year,cls]],'existing V102 promotion required');
  const priorAttendance=await get('guardian',attendanceFor(cedar,learner),200,{noStore:true,step:'prior attendance'});
  assert.ok(priorAttendance.length===1&&priorAttendance[0].date===day&&priorAttendance[0].status==='PRESENT',
    'V102 source attendance required');
  const invoices=await get('guardian',cedar+'/my-fee-invoices');
  assert.equal(invoices.length,1,'one existing target invoice');
  const bill=exactUUID(invoices[0].id,'prior issued invoice missing');
  assert.ok(bill!==siblingInvoice&&bill!==willowInvoice,'wrong invoice selected');
  const priorInvoice=await get('guardian',issuedFor(cedar,bill));
  const staffInvoice=await get('finance',cedar+'/fee-invoices/'+bill);
  assert.ok(staffInvoice.invoice.studentId===learner&&staffInvoice.invoice.state==='ISSUED','same exact issued invoice expected');
  const priorSibling=await get('wrong',issuedFor(cedar,siblingInvoice));
  const priorWillow=await get('guardian',issuedFor(willow,willowInvoice));

  const invitePath=cedar+'/students/'+learner+'/account-invites';
  const redeem=school=>school+'/member-invites/redeem';
  const own=cedar+'/my-student-homework';
  await get('learner',cedar+'/my-student',404);
  await get('learner',own,403);
  await post('guardian',invitePath,{email:claims.learner.email},403);
  const invite=await post('registrar',invitePath,{email:claims.learner.email},201,{noStore:true,step:'exact private learner invite'});
  assert.ok(invite&&Object.keys(invite).sort().join(',')==='expiresAt,id,token'&&typeof invite.token==='string'
    &&/^[-\w]{43}$/.test(invite.token)&&uuid.test(invite.id)&&Number.isFinite(Date.parse(invite.expiresAt)),
  'expected one-time invite shape');
  await post('guardian',redeem(cedar),{token:invite.token},404,{step:'guardian must not redeem learner invite'});
  await post('wrong',redeem(cedar),{token:invite.token},404,{step:'other account must not redeem learner invite'});
  await post('learner',redeem(willow),{token:invite.token},404,{step:'foreign school must not redeem learner invite'});
  await post('learner',redeem(cedar),{token:invite.token},204,{step:'verified redemption binds the original learner'});
  await post('learner',redeem(cedar),{token:invite.token},404,{step:'one-time student invite'});
  const myStudent=await get('learner',cedar+'/my-student',200,{step:'exact signed student-account link'});
  assert.ok(Object.keys(myStudent).join(',')==='displayName'&&myStudent.displayName===priorCase.applicantName,
    'signed own account must read enrolled learner');
  await get('guardian',cedar+'/my-student',404);
  await get('learner',willow+'/my-student',404);
  same(await get('learner',own),[],'no homework before exact publication');

  const classRoot=(school,classId)=>school+'/academic-years/'+year+'/classes/'+classId+'/homework';
  const input={termId:term,subjectId:subject,title,instructions,dueOn:due};
  await post('teacher',classRoot(cedar,unassignedClass),input,403,{step:'teacher is not attached to control class'});
  await post('teacher',classRoot(willow,cls),input,403,{step:'teacher is not attached to foreign school'});
  const created=await post('teacher',classRoot(cedar,cls),input,201,{step:'assigned teacher drafts retained-source homework'});
  const item=exactUUID(created.id,'one synthetic assignment expected');
  assert.ok(created.published===false&&created.revision===0&&created.dueOn===due,'private draft must remain unpublished');
  const homework=classRoot(cedar,cls)+'/'+item;
  const learnerAnswer=own+'/'+item+'/submission';
  same(await get('learner',own),[],'draft must not become visible');
  await put('learner',learnerAnswer,{answer,expectedRevision:0},404,{step:'draft cannot receive submissions'});
  await put('teacher',homework+'/publication',{published:true,expectedRevision:1},409);
  const published=await put('teacher',homework+'/publication',{published:true,expectedRevision:0},200,{step:'assigned teacher publishes exact draft'});
  assert.ok(published.id===item&&published.published===true&&published.revision===1,'exact publish revision required');
  const available=await get('learner',own);
  assert.ok(available.length===1&&available[0].id===item&&available[0].submissionRevision===null&&available[0].dueOn===due,
    'only exact published retained-source homework may be visible');
  same(await get('wrong',own),[],'valid linked peer in different class sees no assignment');
  await get('wrong',learnerAnswer,404);
  await put('wrong',learnerAnswer,{answer,expectedRevision:0},404,{step:'out-of-class verified peer'});
  await put('guardian',learnerAnswer,{answer,expectedRevision:0},403,{step:'guardian is not a verified learner account'});
  await put('learner',willow+'/my-student-homework/'+item+'/submission',{answer,expectedRevision:0},403,{step:'foreign tenant denied'});
  const mine=await put('learner',learnerAnswer,{answer,expectedRevision:0},200,{step:'exact linked learner submits once'});
  assert.ok(Object.keys(mine).sort().join(',')==='answer,revision,submittedAt'&&mine.revision===1&&mine.answer===answer
    &&Number.isFinite(Date.parse(mine.submittedAt)),'exact revision receipt expected');
  await put('learner',learnerAnswer,{answer:'Synthetic rejected overwrite.',expectedRevision:0},409);
  same(await get('learner',learnerAnswer),mine,'exact own answer unchanged on stale attempt');
  const staff=await get('teacher',homework+'/submissions');
  assert.ok(staff.length===1&&staff[0].studentId===learner&&staff[0].revision===1&&staff[0].answer===answer,
    'review must contain this exact learner only');
  await get('guardian',homework+'/submissions',403);
  await get('wrong',learnerAnswer,404);
  same(await get('registrar',placements),priorPlacements,'both original placements remain unchanged');
  same(await get('guardian',attendanceFor(cedar,learner),200,{noStore:true}),priorAttendance,'source attendance unchanged');
  same(await get('guardian',issuedFor(cedar,bill)),priorInvoice,'prior issued invoice unchanged');
  same(await get('wrong',issuedFor(cedar,siblingInvoice)),priorSibling,'peer invoice unchanged');
  same(await get('guardian',issuedFor(willow,willowInvoice)),priorWillow,'foreign invoice unchanged');
  await get('wrong',issuedFor(cedar,bill),404);
});

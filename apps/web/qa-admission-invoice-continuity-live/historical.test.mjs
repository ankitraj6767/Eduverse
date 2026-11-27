import assert from 'node:assert/strict';
import {constants} from 'node:fs';
import {lstat, open, realpath} from 'node:fs/promises';
import {dirname, resolve} from 'node:path';
import {Agent, request} from 'node:http';
import {connect} from 'node:net';
import {test} from 'node:test';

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

// This continuation starts on the same disposable database after V101 succeeds
// and the migration owner seals the V102 baseline. Reuse the V101 transport
// boundary without importing/re-registering or modifying that frozen test.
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

async function loadPrivateSigners(filename) {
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
      return Object.fromEntries(Object.values(slots).map(slot=>[slot,parsed.tokens[slot]]));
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

test('attendance and successor promotion preserve the same newly admitted learner’s issued invoice', {timeout:75_000}, async () => {
  // Native HTTP debug logging can disclose headers; refuse it before loading signers.
  if (process.env.NODE_DEBUG || process.env.NODE_DEBUG_NATIVE || process.env.NODE_V8_COVERAGE)
    throw new Error('Disable Node debug logging and coverage before the signed bridge.');
  const file = process.env.EDUVERSE_SMOKE_ADMISSION_INVOICE_CONTINUITY_FIXTURE;
  if (!file) throw new Error('Prepare the disposable signed admission-invoice continuity fixture.');
  const tokens=await loadPrivateSigners(file);
  const claims = {};
  const now=Math.floor(Date.now()/1000);
  for (const [actor,slot] of Object.entries(slots)) {
    claims[actor]=syntheticClaims(tokens[slot],now);
  }
  assert.equal(new Set(Object.values(claims).map(c=>c.sub)).size, 5, 'distinct signers');
  assert.ok(claims.guardian.email === 'new-member@example.test' && claims.guardian.email !== claims.wrong.email,
    'the fixture must have distinct recipient and control addresses');

  // Never log request bodies, headers, transport errors, invite contents or bearer values.
  async function req(actor, method, path, status, body, {privateReceipt=false} = {}) {
    const context = (actor ?? 'anonymous')+' '+method+' '+path;
    assert.ok(path.startsWith('/') && !path.startsWith('//'), 'relative API path required');
    const headers = {};
    if (actor) headers.Authorization='Bearer '+tokens[slots[actor]];
    let payload;
    if (body!==undefined) {
      payload=Buffer.from(JSON.stringify(body),'utf8');
      assert.ok(payload.length<=8192,'bounded synthetic request required');
      headers['Content-Type']='application/json';
      headers['Content-Length']=payload.length;
    }
    let response;
    try {
      response=await directHttp(apiPort,method,'/api/v1'+path,headers,payload);
    } catch { throw new Error(context+': local request failed'); }
    assert.equal(response.status,status,context);
    if (privateReceipt) assert.ok(typeof response.cache==='string' &&
      response.cache.split(',').some(d=>d.trim().toLowerCase()==='no-store'),context+': private receipt requires no-store');
    if (status===204 || status>=400) return null;
    try { return JSON.parse(response.text); } catch { throw new Error(context+': invalid JSON receipt'); }
  }
  const get=(actor,path,status=200,options)=>req(actor,'GET',path,status,undefined,options);
  const put=(actor,path,body,status=200)=>req(actor,'PUT',path,status,body);
  const family=school=>school+'/my-fee-invoices';
  // Recover the one real V101 case/student from existing authorized projections;
  // the continuation is intentionally unable to create substitute records.
  const original=await get('guardian',form+'/my-application');
  assert.ok(original?.outcome==='ADMITTED' && /^APP-[A-F0-9]{32}$/.test(original.reference),
    'exact V101 verified applicant receipt required');
  const cases=await get('registrar',cedar+'/admission-cases?limit=5');
  assert.equal(cases.length,1);
  const prior=cases.find(c=>c.reference===original.reference);
  assert.ok(prior && prior.outcome==='ADMITTED' && prior.revision===2 && uuid.test(prior.id),
    'V101 exact case must already exist');
  const enrolled=await get('registrar',cedar+'/admission-cases/'+prior.id+'/enrollment');
  const learner=enrolled.studentId;
  assert.ok(uuid.test(learner) && learner!==sibling && enrolled.caseId===prior.id && enrolled.studentNumber===studentNumber,
    'V101 enrollment receipt must be exact');
  const children=await get('guardian',cedar+'/my-children');
  assert.deepEqual(children.map(c=>c.studentId),[learner]);
  const shortlist=await get('guardian',family(cedar));
  assert.equal(shortlist.length,1);
  const bill=shortlist[0].id;
  assert.ok(uuid.test(bill) && bill!==siblingInvoice && bill!==willowInvoice,'new exact V101 invoice required');
  const exact=family(cedar)+'/'+bill;
  const issued=await get('guardian',exact);
  assert.deepEqual(issued.invoice,shortlist[0]);
  assert.equal(issued.invoice.totalMinor,600000);
  const staffBill=cedar+'/fee-invoices/'+bill;
  const authorizedBilling=await get('finance',staffBill);
  assert.equal(authorizedBilling.invoice.studentId,learner);
  assert.equal(authorizedBilling.invoice.state,'ISSUED');
  assert.deepEqual(authorizedBilling.lines,issued.lines);
  const controlCedar=await get('wrong',family(cedar)+'/'+siblingInvoice);
  const controlWillow=await get('guardian',family(willow)+'/'+willowInvoice);

  const markRoot=(school,classId)=>school+'/academic-years/'+year+'/classes/'+classId+'/attendance/'+day;
  const mark=markRoot(cedar,cls)+'/'+learner;
  const attendance=(school,child)=>school+'/my-attendance/children/'+child+'?from='+day+'&to='+day;
  const placements=cedar+'/students/'+learner+'/placements';
  const source=cedar+'/academic-years/'+year+'/students/'+learner+'/promotion';
  const targets={targetYearId:targetYear,targetClassId:targetClass};
  const input={status:'PRESENT',expectedRevision:0};
  const tuple=p=>[p.yearId,p.classId];
  const history=()=>get('guardian',attendance(cedar,learner),200,{privateReceipt:true});

  const sourceBefore=await get('registrar',placements);
  assert.deepEqual(sourceBefore.map(tuple),[[year,cls]]);
  assert.deepEqual(await history(),[]);
  await put('guardian',mark,input,403);
  await put('teacher',markRoot(cedar,unassignedClass)+'/'+learner,input,403);
  await put('teacher',markRoot(willow,cls)+'/'+learner,input,403);
  await put('teacher',markRoot(cedar,cls)+'/'+sibling,input,404);
  const marked=await put('teacher',mark,input);
  assert.deepEqual(marked,{studentId:learner,status:'PRESENT',revision:1});
  await put('teacher',mark,{status:'ABSENT',expectedRevision:0},409);
  const priorAttendance=await history();
  assert.deepEqual(priorAttendance,[{cursor:day+'~'+year,date:day,status:'PRESENT',
    classLabel:'QA V101 Receiving Class',section:'A',yearLabel:'QA V101 Billing Year'}]);
  await get('wrong',attendance(cedar,learner),404);
  await get('guardian',attendance(cedar,sibling),404);
  await get('guardian',attendance(willow,learner),404);

  await put('guardian',source,targets,403);
  await put('teacher',source,targets,403);
  await put('registrar',source,{targetYearId:year,targetClassId:unassignedClass},422);
  const promoted=await put('registrar',source,targets);
  assert.deepEqual(Object.keys(promoted).sort(),['promotedAt','sourceYearId','studentId','targetClassId','targetYearId']);
  assert.equal(promoted.studentId,learner);
  assert.equal(promoted.sourceYearId,year);
  assert.equal(promoted.targetYearId,targetYear);
  assert.equal(promoted.targetClassId,targetClass);
  assert.ok(Number.isFinite(Date.parse(promoted.promotedAt)),'stored promotion instant required');
  assert.deepEqual(await put('registrar',source,targets),promoted);
  await put('registrar',source,{...targets,targetClassId:unassignedClass},409);
  const currentPlacements=await get('registrar',placements);
  assert.deepEqual(currentPlacements.map(tuple),[[targetYear,targetClass],[year,cls]]);
  assert.deepEqual(currentPlacements[1],sourceBefore[0]);
  assert.deepEqual(await get('teacher',markRoot(cedar,cls)),[marked]);
  assert.deepEqual(await history(),priorAttendance);
  assert.deepEqual(await get('guardian',exact),issued);
  assert.deepEqual(await get('finance',staffBill),authorizedBilling);
  assert.deepEqual(await get('guardian',family(cedar)),shortlist);
  assert.deepEqual(await get('wrong',family(cedar)+'/'+siblingInvoice),controlCedar);
  assert.deepEqual(await get('guardian',family(willow)+'/'+willowInvoice),controlWillow);
  await get('wrong',exact,404);
  await get('guardian',family(willow)+'/'+bill,404);
  await get('guardian',attendance(willow,learner),404);
});

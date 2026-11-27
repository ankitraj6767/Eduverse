import assert from 'node:assert/strict';
import {constants} from 'node:fs';
import {lstat, open, realpath} from 'node:fs/promises';
import {dirname, resolve} from 'node:path';
import {Agent, createServer, request, setGlobalProxyFromEnv} from 'node:http';
import {connect} from 'node:net';
import {test} from 'node:test';

const ipv4 = '127.0.0.1';
const apiPort = 8080;
const maxReply = 64 * 1024;
const cedar = '/schools/ab100000-0000-4000-8000-000000000001';
const willow = '/schools/ab100000-0000-4000-8000-000000000002';
const form = '/public/schools/cedar-school/admission-forms/qa-admission-invoice';
const slots = {registrar:'registrar', decision:'reviewer', finance:'publisher', guardian:'guardian', wrong:'student'};
const uuid = /^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const year = 'ae010000-0000-4000-8001-000000000001';
const cls = 'ae010000-0000-4000-8002-000000000001';
const sibling = 'ae010000-0000-4000-8003-000000000001';
const siblingInvoice = 'ae010000-0000-4000-8005-000000000001';
const willowInvoice = 'ae010000-0000-4000-8005-000000000002';
const name = 'Synthetic V101 New Applicant';
const studentNumber = 'QA-V101-NEW-LEARNER';
const lines = [
  {label:'QA V101 First Installment',amountMinor:210001,dueOn:'2027-04-15'},
  {label:'QA V101 Second Installment',amountMinor:389999,dueOn:'2027-09-15'},
];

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

async function onLoopback(server, t) {
  t.after(async()=> {
    if (server.listening) {
      server.closeAllConnections();
      await new Promise(resolve=>server.close(resolve));
    }
  });
  return await new Promise((resolve,reject)=>{
    server.once('error',reject);
    server.listen(0,ipv4,()=>resolve(server.address().port));
  });
}

test('direct bridge transport ignores ambient proxy and never follows redirects', {timeout:8_000}, async t=>{
  // Only throwaway local endpoints and inert values; never opens the signer fixture.
  let intercepted=0, received=0;
  const proxyPort=await onLoopback(createServer((_req,res)=>{
    intercepted++;
    res.writeHead(502); res.end();
  }),t);
  const port=await onLoopback(createServer((req,res)=>{
    received++;
    if (req.url==='/redirect') {
      res.writeHead(302,{location:`http://${ipv4}:${proxyPort}/unexpected`});
      res.end();
    } else if (req.url==='/oversize') {
      res.end(Buffer.alloc(maxReply+1,'s'));
    } else if (req.url==='/stall') {
      // No response: prove the absolute timeout also bounds stalled headers.
    } else {
      const chunks=[];
      req.on('data',chunk=>chunks.push(chunk));
      req.on('end',()=>res.end(JSON.stringify({
        originalPath:req.url,auth:req.headers.authorization,body:Buffer.concat(chunks).toString('utf8'),
      })));
    }
  }),t);
  const restore=setGlobalProxyFromEnv({HTTP_PROXY:`http://${ipv4}:${proxyPort}`,NO_PROXY:''});
  try {
    // Verify the ambient-proxy control is active using a harmless GET first.
    const globalStatus=await new Promise((resolve,reject)=>{
      const req=request({hostname:ipv4,port,path:'/proxy-control',signal:AbortSignal.timeout(1000)},res=>{
        res.resume(); res.on('end',()=>resolve(res.statusCode));
      });
      req.on('error',()=>reject(new Error('Local proxy control failed.')));
      req.end();
    });
    assert.equal(globalStatus,502);
    assert.equal(intercepted,1);
    const result=await directHttp(port,'POST','/direct',{Authorization:'Bearer inert-no-credential'},'inert-not-an-invite');
    assert.equal(result.status,200);
    assert.deepEqual(JSON.parse(result.text),{originalPath:'/direct',auth:'Bearer inert-no-credential',body:'inert-not-an-invite'});
    assert.equal((await directHttp(port,'GET','/redirect',{})).status,302);
    await assert.rejects(directHttp(port,'GET','/oversize',{}),{message:'Direct loopback operation failed.'});
    await assert.rejects(directHttp(port,'GET','/stall',{},undefined,250),{message:'Direct loopback operation failed.'});
    assert.equal(received,4);
    assert.equal(intercepted,1); // Only the harmless global negative control.
  } finally { restore(); }
});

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

test('one signed public application becomes one placed learner and one privately issued invoice', {timeout:75_000}, async () => {
  // Native HTTP debug logging can disclose headers; refuse it before loading signers.
  if (process.env.NODE_DEBUG || process.env.NODE_DEBUG_NATIVE || process.env.NODE_V8_COVERAGE)
    throw new Error('Disable Node debug logging and coverage before the signed bridge.');
  const file = process.env.EDUVERSE_SMOKE_ADMISSION_INVOICE_BRIDGE_FIXTURE;
  if (!file) throw new Error('Prepare the disposable signed admission-to-invoice fixture.');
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
  const post=(actor,path,body,status=200,options)=>req(actor,'POST',path,status,body,options);
  const put=(actor,path,body,status=200)=>req(actor,'PUT',path,status,body);
  const family=school=>school+'/my-fee-invoices';
  const redeem=school=>school+'/member-invites/redeem';
  const publicReceipt=form+'/my-application';
  const applicantInput={applicantName:name,answers:{program:'Day'}};

  await get('guardian',cedar+'/my-children',403);
  await get('guardian',family(cedar),403);
  const willowBefore = await get('guardian',family(willow)+'/'+willowInvoice);
  assert.equal(willowBefore.invoice.id,willowInvoice);
  const siblingBefore = await get('wrong',family(cedar)+'/'+siblingInvoice);
  assert.equal(siblingBefore.invoice.id,siblingInvoice);
  assert.deepEqual(await get('registrar',cedar+'/admission-cases?limit=5'),[]);
  await get('guardian',publicReceipt,404);
  const receipt=await post('guardian',form+'/applications',applicantInput);
  assert.deepEqual(Object.keys(receipt).sort(),['outcome','reference','submittedAt']);
  assert.ok(/^APP-[A-F0-9]{32}$/.test(receipt.reference));
  assert.equal(receipt.outcome,'OPEN');
  assert.ok(Number.isFinite(Date.parse(receipt.submittedAt)));
  assert.deepEqual(await post('guardian',form+'/applications',applicantInput),receipt);
  await get('wrong',publicReceipt,404);
  await get('guardian',cedar+'/admission-cases?limit=5',403);
  await get('registrar',willow+'/admission-cases?limit=5',403);
  const cases=await get('registrar',cedar+'/admission-cases?limit=5');
  assert.equal(cases.length,1);
  const current=cases.find(c=>c.reference===receipt.reference);
  assert.ok(current && uuid.test(current.id) && current.revision===0 && current.stageKey==='start');
  const staffCase=cedar+'/admission-cases/'+current.id;
  const move=(actor,targetStage,expectedRevision,status=200)=>post(actor,staffCase+'/moves',{targetStage,expectedRevision},status);
  const enroll=staffCase+'/enrollment';
  const enrollmentInput={studentNumber,expectedRevision:2};

  await put('registrar',enroll,{...enrollmentInput,expectedRevision:0},422);
  await move('registrar','admitted',0,422);
  assert.equal((await move('registrar','review',0)).revision,1);
  await move('registrar','admitted',1,403);
  await move('decision','admitted',0,409);
  assert.equal((await move('decision','admitted',1)).outcome,'ADMITTED');
  assert.deepEqual(await get('guardian',publicReceipt+'/verified-status',200,{privateReceipt:true}),
    {outcome:'ADMITTED',submittedAt:receipt.submittedAt});
  await put('decision',enroll,enrollmentInput,403);
  await put('registrar',enroll,{...enrollmentInput,expectedRevision:1},409);
  const enrolled=await put('registrar',enroll,enrollmentInput);
  assert.ok(uuid.test(enrolled.studentId) && enrolled.studentId!==sibling);
  assert.equal(enrolled.caseId,current.id);
  assert.equal(enrolled.studentNumber,studentNumber);
  assert.deepEqual(await put('registrar',enroll,enrollmentInput),enrolled);
  await put('registrar',enroll,{...enrollmentInput,studentNumber:'QA-V101-DENY-REPLAY'},409);

  const learner = enrolled.studentId;
  const invite=await post('registrar',cedar+'/students/'+learner+'/guardian-invites',
    {email:claims.guardian.email},201,{privateReceipt:true});
  assert.ok(invite && Object.keys(invite).sort().join(',')==='expiresAt,id,token','exact invite receipt keys');
  assert.ok(typeof invite?.token==='string' && /^[A-Za-z0-9_-]{43}$/.test(invite.token),'valid one-time handle');
  assert.ok(uuid.test(invite.id),'valid invite identifier');
  await get('guardian',cedar+'/my-children',403);
  await post('wrong',redeem(cedar),{token:invite.token},404);
  await post('guardian',redeem(willow),{token:invite.token},404);
  await post('guardian',redeem(cedar),{token:invite.token},204);
  await post('guardian',redeem(cedar),{token:invite.token},404);
  assert.deepEqual(await get('guardian',cedar+'/my-children'),[{studentId:learner,displayName:name}]);
  assert.equal((await get('wrong',cedar+'/my-children'))[0].studentId,sibling);
  await get('guardian',cedar+'/students/'+learner,403);

  const plans=cedar+'/fee-plans';
  const plan=await post('finance',plans,{yearId:year,classId:cls,label:'QA V101 New Fee Plan',currency:'INR',lines},201);
  assert.equal(plan.plan.revision,0);
  assert.equal(plan.plan.published,false);
  assert.deepEqual(plan.lines,lines);
  assert.equal(plan.totalMinor,600000);
  assert.ok(uuid.test(plan.plan.id),'valid plan identifier');
  const planPath=plans+'/'+plan.plan.id;
  const draftPath=planPath+'/draft-invoices/'+learner;
  assert.equal((await put('finance',planPath+'/publication',{expectedRevision:0,published:true})).plan.revision,1);
  await put('finance',draftPath,{expectedPlanRevision:1},422);
  const placement=cedar+'/academic-years/'+year+'/students/'+learner+'/placement';
  await put('guardian',placement,{classId:cls},403);
  assert.deepEqual(await put('registrar',placement,{classId:cls}),{studentId:learner,yearId:year,classId:cls});
  await put('finance',draftPath,{expectedPlanRevision:0},409);
  const draft=await put('finance',draftPath,{expectedPlanRevision:1});
  assert.equal(draft.invoice.studentId,learner);
  assert.equal(draft.invoice.planId,plan.plan.id);
  assert.equal(draft.invoice.state,'DRAFT');
  assert.equal(draft.invoice.issuedAt,null);
  assert.deepEqual(await put('finance',draftPath,{expectedPlanRevision:1}),draft);
  const id=draft.invoice.id;
  assert.ok(uuid.test(id),'valid invoice identifier');
  const exact=family(cedar)+'/'+id;
  const issue=cedar+'/fee-invoices/'+id+'/issue';
  await get('guardian',exact,404);
  assert.deepEqual(await get('guardian',family(cedar)),[]);
  await put('guardian',issue,{expectedRevision:0},403);
  await put('finance',issue,{expectedRevision:1},409);
  const issued=await put('finance',issue,{expectedRevision:0});
  assert.equal(issued.invoice.state,'ISSUED');
  assert.equal(issued.invoice.revision,1);
  assert.equal(issued.invoice.id,id);
  assert.deepEqual(issued.lines,lines);
  assert.equal(issued.totalMinor,600000);
  await put('finance',issue,{expectedRevision:0},409);
  const visible=await get('guardian',exact);
  assert.deepEqual(visible,{invoice:{id,reference:issued.invoice.reference,studentName:name,currency:'INR',
    issuedAt:issued.invoice.issuedAt,totalMinor:600000,currencyMinorDigits:2},lines});
  assert.deepEqual(await get('guardian',family(cedar)),[visible.invoice]);
  await get('wrong',exact,404);
  await get('guardian',family(cedar)+'/'+siblingInvoice,404);
  await get('guardian',family(willow)+'/'+id,404);
  await get('guardian',family(cedar)+'/'+willowInvoice,404);
  await get('finance',exact,404);
  await get(null,exact,401);
  assert.deepEqual(await get('guardian',family(willow)+'/'+willowInvoice),willowBefore);
  assert.deepEqual(await get('wrong',family(cedar)+'/'+siblingInvoice),siblingBefore);
  await get('guardian',cedar+'/fee-invoices/'+id+'/recorded-payments/integrity',403);
  const integrity=await get('finance',cedar+'/fee-invoices/'+id+'/recorded-payments/integrity',200,{privateReceipt:true});
  assert.equal(integrity.status,'UNRECORDED');
  assert.equal(integrity.activeRecordedMinor,'0');
  assert.equal(integrity.remainingMinor,'600000');
});

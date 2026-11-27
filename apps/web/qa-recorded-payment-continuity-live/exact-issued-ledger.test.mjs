// TEST ONLY. Deliberately inert recording of fabricated cashbook amounts in fresh disposable local services.
import assert from 'node:assert/strict';
import {constants} from 'node:fs';
import {lstat,open,realpath} from 'node:fs/promises';
import {dirname,resolve} from 'node:path';
import {Agent,request} from 'node:http';
import {connect} from 'node:net';
import {test} from 'node:test';
import {isDeepStrictEqual} from 'node:util';

const ipv4='127.0.0.1',apiPort=8080,maxReply=64*1024;
const cedar='/schools/ab100000-0000-4000-8000-000000000001';
const willow='/schools/ab100000-0000-4000-8000-000000000002';
const slots={issuer:'registrar',recorder:'reviewer',reverser:'publisher',family:'guardian',peer:'student'};
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const id=(group,index)=>'ae150000-0000-4000-800'+group+'-'+String(index).padStart(12,'0');
const year=id(1,1),classId=id(2,1),learner=id(3,1),peerInvoice=id(5,1),willowInvoice=id(5,2);
const planLabel='QA Recorded Continuity New Plan';
const reason='Synthetic duplicate cashbook entry';
const [firstOperation,raceOne,raceTwo,deniedOperation]=[1,2,3,4].map(i=>id(6,i));
const zone='Asia/Kolkata';
const ledger=(school,invoice)=>school+'/fee-invoices/'+invoice+'/recorded-payments';
const privateFamilyLedger=(school,invoice)=>school+'/my-fee-invoices/'+invoice+'/recorded-payments';
const same=(left,right,message)=>assert.ok(isDeepStrictEqual(left,right), message);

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

function day(instant) {
  const parts=new Intl.DateTimeFormat('en-GB',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(instant);
  return ['year','month','day'].map(kind=>parts.find(part=>part.type===kind).value).join('-');
}
function shifted(date,delta) {
  const utc=new Date(date+'T12:00:00Z');
  utc.setUTCDate(utc.getUTCDate()+delta);
  return utc.toISOString().slice(0,10);
}
function paymentExact(payment,operation,reversed) {
  assert.ok(payment&&typeof payment==='object'&&!Array.isArray(payment),'synthetic receipt object required');
  same(Object.keys(payment).sort(),['amountMinor','createdAt','id','method','receiptReference','receivedOn','reversed','reversedAt'],
    'receipt has only its authorized projection (no operation key, private reason or identities)');
  assert.ok(typeof payment.id==='string'&&payment.id.length===36&&uuid.test(payment.id)&&
    payment.receiptReference==='RCPT-'+payment.id.replaceAll('-','').toUpperCase(),'receipt identifier/reference shape');
  assert.ok(payment.amountMinor===operation.amountMinor&&payment.method===operation.method&&payment.receivedOn===operation.receivedOn&&
    typeof payment.createdAt==='string'&&Number.isFinite(Date.parse(payment.createdAt))&&payment.reversed===reversed,'exact receipt values');
  assert.ok(reversed?typeof payment.reversedAt==='string'&&Date.parse(payment.reversedAt)>=Date.parse(payment.createdAt):
    payment.reversedAt===null,'explicit reversal marker and temporal integrity');
}
function ledgerExact(value,amount,rows) {
  assert.ok(value&&typeof value==='object','ledger object required');
  same(Object.keys(value).sort(),['balance','payments'],'exact ledger projection');
  same(value.balance,{currency:'KWD',currencyMinorDigits:3,invoiceMinor:1234,recordedMinor:amount,remainingMinor:1234-amount},
    'exact integer minor-unit ledger balance');
  assert.ok(Array.isArray(value.payments)&&value.payments.length===rows.length,'exact bounded number of internal receipts');
  same([...value.payments].sort((a,b)=>a.id.localeCompare(b.id)),[...rows].sort((a,b)=>a.id.localeCompare(b.id)),
    'ledger retains the exact immutable receipts and reversal marker only');
}
function integrityExact(value,{days,firstDue,secondDue},gross,reversed,active,remaining,status) {
  assert.ok(days.has(value?.schoolToday),'school-local date too far from reviewed plan date');
  const schoolToday=value.schoolToday;
  assert.ok(firstDue<=schoolToday&&schoolToday<secondDue,'expected only first installment due');
  same(value,{currency:'KWD',currencyMinorDigits:3,schoolToday,invoiceMinor:'1234',scheduledThroughTodayMinor:'501',
    grossRecordedMinor:gross,reversedMinor:reversed,activeRecordedMinor:active,remainingMinor:remaining,status,discrepancies:[]},
    'canonical decimal-string totals and no discrepancy');
}

test('genuine signed issue to internal receipt, concurrent balance protection and exact append-only reversal', {timeout:75_000},async()=>{
  if(process.env.NODE_DEBUG||process.env.NODE_DEBUG_NATIVE||process.env.NODE_V8_COVERAGE)
    throw new Error('Disable Node debug logging or coverage before this signed proof.');
  const fixture=process.env.EDUVERSE_SMOKE_RECORDED_PAYMENT_CONTINUITY_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed recorded-payment continuity fixture.');
  const tokens=await loadPrivateSigners(fixture),checkAt=Math.floor(Date.now()/1000);
  const claims=Object.fromEntries(Object.entries(slots).map(([actor,slot])=>[actor,syntheticClaims(tokens[slot],checkAt)]));
  assert.ok(new Set(Object.values(claims).map(c=>c.sub)).size===5&&new Set(Object.values(claims).map(c=>c.email)).size===5,
    'five distinct verified disposable signers required');
  const privateMarkers=[...Object.values(claims).flatMap(c=>[c.sub,c.email]),...Object.values(tokens),reason,
    firstOperation,raceOne,raceTwo,deniedOperation];
  async function req(actor,method,path,expected,body,{privateReply=false}={}) {
    const context=(actor??'anonymous')+' '+method+' '+path;
    assert.ok(/^\/schools\//.test(path),'relative private API path required');
    const headers={Accept:'application/json'};
    if(actor)headers.Authorization='Bearer '+tokens[slots[actor]];
    let payload;
    if(body!==undefined){
      payload=Buffer.from(JSON.stringify(body),'utf8');
      assert.ok(payload.length<=8192,'bounded synthetic request required');
      headers['Content-Type']='application/json';
      headers['Content-Length']=payload.length;
    }
    let reply;
    try { reply=await directHttp(apiPort,method,'/api/v1'+path,headers,payload); }
    catch { throw new Error(context+': direct disposable API request failed'); }
    assert.ok((Array.isArray(expected)?expected:[expected]).includes(reply.status),context+': unexpected status '+reply.status);
    assert.ok(!privateMarkers.some(marker=>reply.text.includes(marker)),context+': response contains private inputs or credentials');
    if(reply.status>=400)return {status:reply.status,body:null};
    if(privateReply)assert.ok(typeof reply.cache==='string'&&reply.cache.split(',').some(token=>token.trim().toLowerCase()==='no-store'),
      context+': exact private no-store response required');
    try{return {status:reply.status,body:JSON.parse(reply.text)};}
    catch {throw new Error(context+': invalid synthetic response');}
  }
  const get=async(actor,path,status=200,privateReply=false)=>(await req(actor,'GET',path,status,undefined,{privateReply})).body;
  const post=async(actor,path,body,status,privateReply=false)=>(await req(actor,'POST',path,status,body,{privateReply})).body;
  const put=async(actor,path,body,status,privateReply=false)=>(await req(actor,'PUT',path,status,body,{privateReply})).body;

  const peerLedger=privateFamilyLedger(cedar,peerInvoice);
  const willowLedger=privateFamilyLedger(willow,willowInvoice);
  const peerBefore=await get('peer',peerLedger,200,true);
  const willowBefore=await get('family',willowLedger,200,true);
  assert.ok(peerBefore?.balance?.invoiceMinor===600&&peerBefore?.payments?.length===0&&
    willowBefore?.balance?.invoiceMinor===900&&willowBefore?.payments?.length===0,'meaningful positive peer and other-school family controls');
  const plans=cedar+'/fee-plans';
  const currencies=await get('issuer',plans+'/currencies');
  assert.ok(Array.isArray(currencies)&&currencies.some(row=>row?.code==='KWD'&&row?.currencyMinorDigits===3),'three-digit currency supported by product API');

  const initialDay=day(Date.now());
  const firstDue=shifted(initialDay,-5),secondDue=shifted(initialDay,5);
  const dates={days:new Set([initialDay,shifted(initialDay,1)]),firstDue,secondDue};
  const lines=[{label:'QA First Installment',amountMinor:501,dueOn:firstDue},
    {label:'QA Second Installment',amountMinor:733,dueOn:secondDue}];
  const initial=await post('issuer',plans,{yearId:year,classId,label:planLabel,currency:'KWD',lines},201);
  const plan=initial?.plan;
  assert.ok(typeof plan?.id==='string'&&plan.id.length===36&&uuid.test(plan.id)&&plan.yearId===year&&plan.classId===classId&&
    plan.currency==='KWD'&&plan.currencyMinorDigits===3&&plan.revision===0&&plan.published===false&&initial.totalMinor===1234,
    'genuine new KWD draft plan');
  same(initial.lines,lines,'exact ordered plan line minor units and dates');
  const exactPlan=plans+'/'+plan.id;
  const published=await put('issuer',exactPlan+'/publication',{published:true,expectedRevision:0},200);
  assert.ok(published.plan.id===plan.id&&published.plan.revision===1&&published.plan.published===true,'publish exact fee plan revision');
  const draftPath=exactPlan+'/draft-invoices/'+learner;
  const draft=await put('issuer',draftPath,{expectedPlanRevision:1},200);
  const invoice=draft?.invoice?.id;
  assert.ok(typeof invoice==='string'&&invoice.length===36&&uuid.test(invoice)&&draft.invoice.planId===plan.id&&draft.invoice.studentId===learner&&
    draft.invoice.state==='DRAFT'&&draft.invoice.revision===0&&draft.invoice.issuedAt===null,'new exact known-learner draft only');
  const staffLedger=ledger(cedar,invoice),familyLedger=privateFamilyLedger(cedar,invoice),staffIntegrity=staffLedger+'/integrity';
  await get('issuer',staffLedger,404);
  await get('family',familyLedger,404);
  const exactInvoice=cedar+'/fee-invoices/'+invoice;
  const issued=await put('issuer',exactInvoice+'/issue',{expectedRevision:0},200);
  assert.ok(issued?.invoice?.id===invoice&&issued.invoice.state==='ISSUED'&&issued.invoice.revision===1&&
    issued.invoice.currencyMinorDigits===3&&Number.isFinite(Date.parse(issued.invoice.issuedAt))&&issued.totalMinor===1234,
    'actual exact invoice issued successfully');
  same(issued.lines,lines,'issued line snapshot matches the planned KWD amounts');
  await get('family',staffIntegrity,403);
  await get('peer',familyLedger,404);
  await get('family',peerLedger,404);
  await get('family',privateFamilyLedger(willow,invoice),404);
  await get('issuer',ledger(willow,invoice),403);
  await get(null,staffLedger,401);

  const pristine=await get('issuer',staffIntegrity,200,true);
  integrityExact(pristine,dates,'0','0','0','1234','UNRECORDED');
  ledgerExact(await get('issuer',staffLedger,200,true),0,[]);
  ledgerExact(await get('family',familyLedger,200,true),0,[]);
  const entry=(operationId,amountMinor)=>({operationId,method:'CASH',amountMinor,receivedOn:pristine.schoolToday});
  const first=entry(firstOperation,501);
  await post('issuer',staffLedger,entry(deniedOperation,501),403);
  await post('reverser',staffLedger,entry(deniedOperation,501),403);
  await post('family',staffLedger,entry(deniedOperation,501),403);
  await post('recorder',staffLedger,{...entry(deniedOperation,1),receivedOn:shifted(pristine.schoolToday,7)},400);
  const original=await post('recorder',staffLedger,first,201,true);
  paymentExact(original,first,false);
  same(await post('recorder',staffLedger,first,200,true),original,'identical operation returns exactly original single receipt');
  await post('recorder',staffLedger,{...first,amountMinor:502},409);
  await post('recorder',ledger(cedar,peerInvoice),first,409);
  ledgerExact(await get('family',familyLedger,200,true),501,[original]);
  integrityExact(await get('issuer',staffIntegrity,200,true),dates,'501','0','501','733','PARTIALLY_RECORDED');

  // Distinct requests compete for the same entire remaining balance; neither is replay of the other.
  const contenders=[entry(raceOne,733),entry(raceTwo,733)];
  const race=await Promise.all(contenders.map(input=>req('recorder','POST',staffLedger,[201,409],input,{privateReply:true})));
  same(race.map(row=>row.status).sort(),[201,409],'exactly one of two distinct competing operations can record funds');
  const won=race.findIndex(row=>row.status===201),winner=race[won].body;
  paymentExact(winner,contenders[won],false);
  assert.ok(winner.id!==original.id,'two real distinct ledger receipts');
  same(await post('recorder',staffLedger,contenders[won],200,true),winner,'winner replay does not add a receipt');
  ledgerExact(await get('issuer',staffLedger,200,true),1234,[original,winner]);
  ledgerExact(await get('family',familyLedger,200,true),1234,[original,winner]);
  integrityExact(await get('issuer',staffIntegrity,200,true),dates,'1234','0','1234','0','FULLY_RECORDED');

  const reverse=staffLedger+'/'+original.id+'/reverse';
  for(const actor of ['recorder','issuer','family'])await put(actor,reverse,{reason},403);
  await put('reverser',ledger(cedar,peerInvoice)+'/'+original.id+'/reverse',{reason},404);
  const reversed=await put('reverser',reverse,{reason},200,true);
  paymentExact(reversed,first,true);
  same({...reversed,reversed:false,reversedAt:null},original,'append-only reversal does not modify original receipt facts');
  same(await put('reverser',reverse,{reason},200,true),reversed,'same exact reversal returns preserved terminal receipt');
  await put('reverser',reverse,{reason:'Synthetic different explanation'},409);
  same(await post('recorder',staffLedger,first,200,true),reversed,'record replay after reversal preserves the terminal result');
  ledgerExact(await get('issuer',staffLedger,200,true),733,[reversed,winner]);
  ledgerExact(await get('family',familyLedger,200,true),733,[reversed,winner]);
  integrityExact(await get('issuer',staffIntegrity,200,true),dates,'1234','501','733','501','PARTIALLY_RECORDED');
  same(await get('issuer',exactInvoice),issued,'exact issued invoice and historical line snapshot remain unchanged');
  same(await get('peer',peerLedger,200,true),peerBefore,'unlinked same-school control ledger is unchanged');
  same(await get('family',willowLedger,200,true),willowBefore,'other-school control ledger is unchanged');
});

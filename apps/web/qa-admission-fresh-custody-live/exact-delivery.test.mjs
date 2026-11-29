import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {constants} from 'node:fs';
import {lstat,open,realpath} from 'node:fs/promises';
import {join} from 'node:path';
import {Agent,request} from 'node:http';
import {connect} from 'node:net';
import {test} from 'node:test';
import {isDeepStrictEqual} from 'node:util';

const cedar='ab100000-0000-4000-8000-000000000001', willow='ab100000-0000-4000-8000-000000000002';
const absent='6e8c0040-0000-4000-8000-000000000099';
const form='/public/schools/cedar-school/admission-forms/qa-admission-invoice';
const staff=(school,caseId)=>'/schools/'+school+'/admission-cases'+(caseId?'/'+caseId:'');
const machine=(school,doc)=>'/internal/schools/'+school+'/admission-documents/'+doc;
const queue=school=>'/internal/schools/'+school+'/admission-document-scan-queue';
const content=(school,caseId,doc)=>staff(school,caseId)+'/documents/'+doc+'/content';
const scanSource=(school,doc,version,sha256)=>machine(school,doc)+'/scan-source?'+new URLSearchParams({version,sha256});
const slots={opener:'registrar',custodian:'reviewer',scanner:'publisher',applicant:'guardian',officer:'student'};
const uuid=/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/;
const hex=/^[a-f0-9]{64}$/;
const storageVersion=/^pblob:[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/;
const matches=(pattern,value)=>typeof value==='string'&&pattern.test(value);
const scannerRole='eduverse-document-scanner', ingestRole='eduverse-document-ingest';
const verdictEvent='qa.same-case.clean.original';
const label='Synthetic 1x1 Color Sample';
// Same complete inert generated 1x1 PNG as the tracked signed V76 proof. Never reads a file to upload.
const bytes=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGMwTpv5HwAENAIyWy0K4AAAAABJRU5ErkJggg==','base64');
const sha=value=>createHash('sha256').update(value).digest('hex');
const digest=sha(bytes);
const tag=kind=>'eduverse.fresh-admission-custody-'+kind+'/v1';
const statusPolicy=(state,canUpload=false,canDownload=false)=>({state,canUpload,canDownload});
const same=(actual,expected,step)=>assert.ok(isDeepStrictEqual(actual,expected),step);
const exact=(value,keys)=>value!==null&&typeof value==='object'&&!Array.isArray(value)&&
  isDeepStrictEqual(Object.keys(value).sort(),[...keys].sort());

class LocalAgent extends Agent {
  createConnection(){return connect({host:'127.0.0.1',port:8080,family:4,autoSelectFamily:false});}
}
async function direct(method,path,headers,payload) {
  const agent=new LocalAgent({keepAlive:false});
  try {
    return await new Promise((resolve,reject)=>{
      const fail=()=>reject(new Error('loopback transport failed'));
      const req=request({hostname:'127.0.0.1',port:8080,method,path:'/api/v1'+path,agent,headers,
        maxHeaderSize:8192,signal:AbortSignal.timeout(6000)},res=>{
        let length=0; const chunks=[];
        res.on('error',fail); res.on('aborted',fail);
        res.on('data',chunk=>{
          length+=chunk.length;
          if(length>65_536){fail();res.destroy();return;}
          chunks.push(chunk);
        });
        res.on('end',()=>res.complete?resolve({status:res.statusCode,headers:res.headers,
          raw:Buffer.concat(chunks,length)}):fail());
      });
      req.on('error',fail); req.end(payload);
    });
  } finally {agent.destroy();}
}

async function workspace(path) {
  try {
    if(!/^\/tmp\/edu-auth-check\.[A-Za-z0-9]{6}$/.test(path)||process.getuid()===0)throw new Error();
    const dir=await lstat(path);
    if(!dir.isDirectory()||dir.uid!==process.getuid()||(dir.mode&0o777)!==0o700||await realpath(path)!==path)
      throw new Error();
    return path;
  } catch {throw new Error('Private disposable custody workspace required.');}
}
async function read(dir,name,mode,limit=4096) {
  try {
    const p=await open(join(dir,name),constants.O_RDONLY|constants.O_NOFOLLOW|constants.O_NONBLOCK);
    try {
      const meta=await p.stat();
      if(!meta.isFile()||meta.nlink!==1||meta.uid!==process.getuid()||(meta.mode&0o777)!==mode||
        meta.size<2||meta.size>limit)throw new Error();
      const result=Buffer.alloc(limit+1);
      const {bytesRead}=await p.read(result,0,result.length,0);
      if(bytesRead!==meta.size||(await p.stat()).size!==meta.size)throw new Error();
      const raw=result.subarray(0,bytesRead);
      return {value:JSON.parse(raw),hash:sha(raw)};
    } finally {await p.close();}
  } catch {throw new Error('Refused invalid private custody handoff.');}
}
async function write(dir,name,value) {
  try {
    const file=await open(join(dir,name),constants.O_CREAT|constants.O_EXCL|constants.O_WRONLY|constants.O_NOFOLLOW,0o600);
    try {await file.writeFile(JSON.stringify(value)+'\n');}
    finally {await file.close();}
  } catch {throw new Error('A custody phase may not reuse its private output. Discard this stack.');}
}
function claims(token,now) {
  try {
    if(typeof token!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(token))throw new Error();
    const c=JSON.parse(Buffer.from(token.split('.')[1],'base64url').toString('utf8'));
    if(!matches(uuid,c.sub)||!['http://localhost:8081/realms/eduverse','http://127.0.0.1:8081/realms/eduverse'].includes(c.iss)||
      ![c.aud].flat().includes('eduverse-api')||!Number.isSafeInteger(c.iat)||!Number.isSafeInteger(c.exp)||
      c.iat>now+5||c.exp<=now+5||c.exp<=c.iat||c.exp-c.iat>300||c.email_verified!==true||
      typeof c.email!=='string'||!c.email.endsWith('@example.test'))throw new Error();
    return c;
  } catch {throw new Error('Fresh exact disposable verified signer required.');}
}
function authorizeMarker(marker,kind,phaseSha256,expectAnchor) {
  const keys=['format','phaseSha256',...(expectAnchor?['anchor']:[])];
  assert.ok(exact(marker,keys)&&marker.format===tag(kind)&&marker.phaseSha256===phaseSha256&&
    (!expectAnchor||matches(hex,marker.anchor)),'missing exact externally owner-checked custody gate');
}
function assertInertDownload(result,step) {
  const h=result.headers;
  same(h['content-type'],'image/png',step+' content type');
  assert.ok(typeof h['content-disposition']==='string'&&
    /^attachment;\s*filename="?Eduverse-Admission-Document\.png"?$/.test(h['content-disposition']),step+' fixed attachment');
  same(h['x-content-type-options'],'nosniff',step+' nosniff');
  assert.ok(typeof h['cache-control']==='string'&&h['cache-control'].split(',').some(x=>x.trim().toLowerCase()==='no-store'),
    step+' no-store');
  assert.ok(result.raw.length===bytes.length&&result.raw.equals(bytes)&&sha(result.raw)===digest,step+' complete exact inert bytes');
  result.raw.fill(0);
}

test('signed fresh application exact document custody phase', {timeout:60_000}, async()=>{
  if(process.env.NODE_DEBUG||process.env.NODE_DEBUG_NATIVE||process.env.NODE_V8_COVERAGE||process.env.NODE_OPTIONS)
    throw new Error('Disable debug and injected flags for private custody.');
  const phase=process.env.EDUVERSE_SMOKE_FRESH_ADMISSION_CUSTODY_PHASE;
  if(!['open','bind','download'].includes(phase))throw new Error('Exact fresh custody phase required.');
  const dir=await workspace(process.env.EDUVERSE_SMOKE_FRESH_ADMISSION_CUSTODY_WORKSPACE);
  const {value:fixture}=await read(dir,'lifecycle-signers.json',0o600,65_536);
  const now=Math.floor(Date.now()/1000);
  const actors=Object.fromEntries(Object.entries(slots).map(([actor,slot])=>[actor,claims(fixture?.tokens?.[slot],now)]));
  assert.equal(new Set(Object.values(actors).map(c=>c.sub)).size,5,'five unrelated disposable signers required');
  assert.ok(fixture.guardianSubject===actors.applicant.sub&&actors.applicant.email==='new-member@example.test',
    'exact original applicant signer');
  for(const [actor,c] of Object.entries(actors)) {
    const roles=Array.isArray(c.realm_access?.roles)?c.realm_access.roles:[];
    assert.ok(roles.includes(scannerRole)===(actor==='scanner')&&!roles.includes(ingestRole)&&
      !roles.includes('eduverse-platform-admin'),'only distinct approved synthetic scanner role');
  }

  async function http(actor,method,path,status,step,data) {
    assert.ok(/^\/(?:schools|public|internal)\//.test(path),'fixed application path required');
    const h=actor?{Authorization:'Bearer '+fixture.tokens[slots[actor]]}:{};
    let payload;
    if(data!==undefined) {
      payload=Buffer.isBuffer(data)?data:Buffer.from(JSON.stringify(data),'utf8');
      assert.ok(payload.length<=4096,'bounded fictional request');
      h['Content-Type']=Buffer.isBuffer(data)?'image/png':'application/json';
      h['Content-Length']=payload.length;
    }
    let result;
    try {result=await direct(method,path,h,payload);}
    catch {throw new Error(step+': loopback transport failed');}
    same(result.status,status,step+' status');
    if(status>=400)assert.ok(!result.headers['content-disposition']?.toLowerCase().startsWith('attachment')&&
      !result.headers['content-type']?.toLowerCase().startsWith('image/'),step+' denied without bytes');
    return result;
  }
  async function json(...args) {
    const result=await http(...args);
    try {return JSON.parse(result.raw);}
    catch {throw new Error('Invalid private custody API response.');}
  }
  const get=(actor,path,step)=>json(actor,'GET',path,200,step);
  const start=()=>write(dir,'fresh-'+phase+'-started.json',{format:tag('attempt'),phase});

  if(phase==='open') {
    await start();
    const listing=staff(cedar)+'?limit=5';
    same(await get('opener',listing,'empty initial intake queue'),[],'must start with no case');
    const receiptEndpoint=form+'/my-application/verified-status';
    await http('applicant','GET',receiptEndpoint,404,'no initial application');
    const receipt=await json('applicant','POST',form+'/applications',200,'verified fresh submission',
      {applicantName:'Synthetic V101 New Applicant',answers:{program:'Day'}});
    assert.ok(exact(receipt,['outcome','reference','submittedAt'])&&receipt.outcome==='OPEN'&&
      matches(/^APP-[0-9A-F]{32}$/,receipt.reference)&&typeof receipt.submittedAt==='string'&&
      Number.isFinite(Date.parse(receipt.submittedAt)),
      'exact minimized new application receipt');
    const cases=await get('opener',listing,'find the freshly accepted case');
    assert.ok(Array.isArray(cases)&&cases.length===1,'exactly one new synthetic application case');
    const caseRow=cases[0];
    assert.ok(caseRow&&matches(uuid,caseRow.id)&&caseRow.reference===receipt.reference&&caseRow.revision===0&&
      caseRow.stageKey==='start','exact submitted case at entry');
    const review=await json('opener','POST',staff(cedar,caseRow.id)+'/moves',200,'move exact case to intake review only',
      {targetStage:'review',expectedRevision:0});
    assert.ok(review?.id===caseRow.id&&review.revision===1&&review.stageKey==='review'&&review.outcome==='OPEN',
      'same open case waiting at review');
    await write(dir,'fresh-case.json',{format:tag('case'),school:cedar,caseId:caseRow.id,
      applicantSubject:actors.applicant.sub,openerSubject:actors.opener.sub});
    return;
  }

  const {value:basis,hash:basisSha256}=await read(dir,'fresh-case.json',0o600);
  assert.ok(exact(basis,['format','school','caseId','applicantSubject','openerSubject'])&&
    basis.format===tag('case')&&basis.school===cedar&&matches(uuid,basis.caseId)&&
    basis.applicantSubject===actors.applicant.sub&&basis.openerSubject===actors.opener.sub,'exact fresh case basis');
  const {caseId}=basis;
  const folder=staff(cedar,caseId);
  const {value:pin}=await read(dir,'fresh-case-owner-ready.json',0o400);
  authorizeMarker(pin,'case-ready',basisSha256,false);

  if(phase==='bind') {
    await start();
    const stage=await get('opener',folder,'live exact open intake case');
    assert.ok(stage?.id===caseId&&stage.revision===1&&stage.stageKey==='review'&&stage.outcome==='OPEN',
      'open intake case remains exact');
    same(await get('custodian',folder+'/document-content-capability','disposable encrypted byte route'),{enabled:true},
      'byte backend explicitly enabled');
    same(await get('custodian',folder+'/documents','fresh admission has no documents'),[],'no seeded admission document');
    same(await get('scanner',queue(cedar),'initial signed scanner queue'),[],'no seeded queued document');
    const intent=await json('custodian','POST',folder+'/document-intents',201,'one private upload intent',{label});
    assert.ok(exact(intent,['id','objectKey','state'])&&matches(uuid,intent.id)&&
      typeof intent.objectKey==='string'&&intent.objectKey.startsWith('staging/')&&uuid.test(intent.objectKey.slice(8))&&
      intent.state==='PENDING','exact fresh pending intent');
    const route=content(cedar,caseId,intent.id);
    same(await get('officer',route+'/availability','no pending delivery'),statusPolicy('PENDING',true),'pending policy');
    await http('officer','GET',route,404,'pending denied');
    same(await json('custodian','PUT',route,201,'bind one immutable encrypted sample',bytes),
      {id:intent.id,state:'SCANNING'},'one bound sample');
    await http('custodian','PUT',route,409,'second upload cannot change immutable bytes',bytes);
    await http('officer','GET',route,404,'unscanned bytes withheld');
    const records=await get('scanner',queue(cedar),'exact queued immutable sample');
    assert.ok(Array.isArray(records)&&records.length===1&&matches(storageVersion,records[0]?.objectVersion),
      'single immutable blob binding');
    const {objectVersion}=records[0];
    same(records,[{id:intent.id,objectKey:intent.objectKey,objectVersion,sha256:digest,sizeBytes:bytes.length,mediaType:'image/png'}],
      'exact queue identity and digest');
    await http('scanner','GET',scanSource(cedar,intent.id,objectVersion,'c'.repeat(64)),404,'wrong digest cannot supply scanner bytes');
    assertInertDownload(await http('scanner','GET',scanSource(cedar,intent.id,objectVersion,digest),200,'authorized exact scanner bytes'),
      'scanner source');
    const clean={eventId:verdictEvent,verdict:'CLEAN',objectKey:intent.objectKey,objectVersion,sha256:digest};
    await http('scanner','POST',machine(cedar,intent.id)+'/scan-results',204,'trusted synthetic matching verdict',clean);
    await http('scanner','POST',machine(cedar,intent.id)+'/scan-results',204,'exact scanner replay does not add another verdict',clean);
    same(await get('scanner',queue(cedar),'clean leaves scanner queue'),[],'exact queue empty after verdict');
    same(await get('officer',route+'/availability','clean status still not byte delivery'),statusPolicy('CLEAN',false,true),
      'closed clean availability projection');
    await write(dir,'fresh-bound.json',{format:tag('bound'),basisSha256,school:cedar,caseId,documentId:intent.id,objectVersion,
      digest,byteLength:bytes.length,verdictEvent,applicantSubject:actors.applicant.sub,openerSubject:actors.opener.sub,
      custodianSubject:actors.custodian.sub,scannerSubject:actors.scanner.sub,officerSubject:actors.officer.sub});
    return;
  }

  const {value:bound,hash:phaseSha256}=await read(dir,'fresh-bound.json',0o600);
  assert.ok(exact(bound,['format','basisSha256','school','caseId','documentId','objectVersion','digest','byteLength',
    'verdictEvent','applicantSubject','openerSubject','custodianSubject','scannerSubject','officerSubject'])&&
    bound.format===tag('bound')&&bound.basisSha256===basisSha256&&bound.school===cedar&&bound.caseId===caseId&&
    matches(uuid,bound.documentId)&&matches(storageVersion,bound.objectVersion)&&bound.digest===digest&&bound.byteLength===bytes.length&&
    bound.verdictEvent===verdictEvent&&Object.keys(actors).every(role=>bound[role+'Subject']===actors[role].sub),
    'exact same original immutable binding required');
  const {value:ready}=await read(dir,'fresh-clean-owner-ready.json',0o400);
  authorizeMarker(ready,'clean-ready',phaseSha256,true);
  await start();
  const route=content(cedar,caseId,bound.documentId);
  await http(null,'GET',route,401,'anonymous attachment denied');
  await http('applicant','GET',route,403,'original applicant has no private delivery role');
  await http('opener','GET',route,403,'intake transition does not grant delivery');
  await http('scanner','GET',route,403,'scanner cannot open staff download');
  await http('officer','GET',content(cedar,absent,bound.documentId),404,'document is bound to original case only');
  await http('officer','GET',content(willow,caseId,bound.documentId),403,'other school cannot use original exact IDs');
  const response=await http('officer','GET',route,200,'exact protected staff attachment');
  assertInertDownload(response,'authorized independent staff delivery');
  await write(dir,'fresh-download.json',{format:tag('download'),phaseSha256,anchor:ready.anchor,
    byteLength:bytes.length,digest,status:200});
});

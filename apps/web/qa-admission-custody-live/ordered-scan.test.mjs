import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1';
const cedar='ab100000-0000-4000-8000-000000000001', willow='ab100000-0000-4000-8000-000000000002';
const current='ad762000-0000-4000-8000-000000000001', unrelated='ad762000-0000-4000-8000-000000000002';
const foreign='ad762000-0000-4000-8000-000000000003';
const staff=(school,caseId)=>'/schools/'+school+'/admission-cases/'+caseId;
const machine=(school,doc)=>'/internal/schools/'+school+'/admission-documents/'+doc;
const queue=(school)=>'/internal/schools/'+school+'/admission-document-scan-queue';
const folder=staff(cedar,current), content=(doc)=>folder+'/documents/'+doc+'/content';
const scanSource=(school,doc,version,sha256)=>machine(school,doc)+'/scan-source?'+new URLSearchParams({version,sha256});
const storageVersion=/^pblob:[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const scanRole='eduverse-document-scanner', ingestRole='eduverse-document-ingest';
// A complete, inert synthetic 1x1 raster PNG. No uploaded files or active content.
const sample=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR4nGMwTpv5HwAENAIyWy0K4AAAAABJRU5ErkJggg==','base64');
const hash=createHash('sha256').update(sample).digest('hex');

test('signed ordered callbacks and opt-in encrypted custody never deliver pending or quarantined bytes', {timeout:75_000},async()=>{
  const file=process.env.EDUVERSE_SMOKE_ADMISSION_CUSTODY_FIXTURE;
  if(!file)throw new Error('Prepare the disposable signed document fixture first.');
  const {tokens}=JSON.parse(await readFile(file,'ascii'));
  const slots={staff:'registrar',scanner:'reviewer',ingest:'publisher',roleOnly:'guardian',allowlistOnly:'student'};
  const jwt=(who)=>{
    const token=tokens?.[slots[who]];
    if(typeof token!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(token))throw new Error('Missing synthetic bearer for '+who);
    return token;
  };
  const claims=Object.fromEntries(Object.keys(slots).map(who=>[who,JSON.parse(Buffer.from(jwt(who).split('.')[1],'base64url'))]));
  assert.equal(new Set(Object.values(claims).map(claim=>claim.sub)).size,5);
  assert.ok(claims.scanner.realm_access?.roles?.includes(scanRole),'Scanner JWT is missing its signed synthetic realm role.');
  assert.ok(claims.roleOnly.realm_access?.roles?.includes(scanRole),'Role-only control is missing its signed synthetic realm role.');
  assert.ok(!claims.allowlistOnly.realm_access?.roles?.includes(scanRole),'Allowlist-only control must not have the scanner role.');
  assert.ok(claims.ingest.realm_access?.roles?.includes(ingestRole),'Ingest JWT is missing its signed synthetic realm role.');
  const http=async(who,url,status,method='GET',data)=>{
    const headers=new Headers();
    if(who)headers.set('Authorization','Bearer '+jwt(who));
    const binary=Buffer.isBuffer(data);
    if(data)headers.set('Content-Type',binary?'image/png':'application/json');
    const response=await fetch(api+url,{
      method,headers,body:binary?data:data?JSON.stringify(data):undefined,redirect:'error',signal:AbortSignal.timeout(8_000),
    });
    assert.equal(response.status,status,(who??'anonymous')+' '+method+' '+url.split('?')[0]);
    if(status>=400){
      assert.ok(!response.headers.get('content-disposition')?.startsWith('attachment'));
      assert.ok(!response.headers.get('content-type')?.startsWith('image/'));
    }
    return response;
  };
  const json=async(...args)=>(await http(...args)).json();
  const availability=(doc,expected)=>json('staff',content(doc)+'/availability',200).then(actual=>assert.deepEqual(actual,expected));
  const states=(state,canUpload=false,canDownload=false)=>({state,canUpload,canDownload});
  const makeIntent=async(label)=>json('staff',folder+'/document-intents',201,'POST',{label});
  const download=async(who,url)=>{
    const response=await http(who,url,200);
    assert.equal(response.headers.get('content-type'),'image/png');
    assert.match(response.headers.get('content-disposition'),/^attachment;\s*filename="?Eduverse-Admission-Document\.png"?$/);
    assert.equal(response.headers.get('x-content-type-options'),'nosniff');
    assert.ok(response.headers.get('cache-control')?.split(',').map(value=>value.trim().toLowerCase()).includes('no-store'));
    const bytes=Buffer.from(await response.arrayBuffer());
    assert.deepEqual(bytes,sample);
    assert.equal(createHash('sha256').update(bytes).digest('hex'),hash);
  };
  assert.deepEqual(await json('staff',folder+'/document-content-capability',200),{enabled:true});
  for(const who of ['staff','ingest','roleOnly','allowlistOnly']){
    await http(who,queue(cedar),403);
  }
  await http(null,queue(cedar),401);
  assert.deepEqual(await json('scanner',queue(cedar),200),[]);

  // Metadata-only attestation deliberately predetermines a version. The existing
  // encrypted local blob endpoint generates its own immutable version at upload, so
  // it cannot supply the same pre-bind event until a separate blob is created.
  const meta=await makeIntent('Synthetic External Metadata Only');
  const metaPath=machine(cedar,meta.id);
  const identity={objectKey:meta.objectKey,objectVersion:'synthetic-admission-metadata-version',sha256:'a'.repeat(64)};
  const event={eventId:'qa.ordered.matched',verdict:'CLEAN',...identity};
  assert.deepEqual(meta,{id:meta.id,objectKey:meta.objectKey,state:'PENDING'});
  await availability(meta.id,states('PENDING',true));
  await http('scanner',metaPath+'/scan-results',409,'POST',event);
  await availability(meta.id,states('PENDING',true));
  await http('staff',metaPath+'/object',403,'PUT',{...identity,sizeBytes:1});
  await http('ingest',machine(willow,meta.id)+'/object',404,'PUT',{...identity,sizeBytes:1});
  await http('ingest',metaPath+'/object',204,'PUT',{...identity,sizeBytes:1});
  await availability(meta.id,states('SCANNING'));
  await http('ingest',metaPath+'/object',204,'PUT',{...identity,sizeBytes:1});
  await http('ingest',metaPath+'/object',409,'PUT',{...identity,sizeBytes:2});
  await http('scanner',metaPath+'/scan-results',409,'POST',{...event,objectVersion:'not-attested'});
  await http('scanner',metaPath+'/scan-results',409,'POST',{...event,sha256:'b'.repeat(64)});
  await http('scanner',machine(willow,meta.id)+'/scan-results',404,'POST',event);
  for(const who of ['staff','ingest','roleOnly','allowlistOnly']){
    await http(who,metaPath+'/scan-results',403,'POST',event);
  }
  await http('scanner',metaPath+'/scan-results',204,'POST',event);
  await http('scanner',metaPath+'/scan-results',204,'POST',event);
  await http('scanner',metaPath+'/scan-results',409,'POST',{...event,verdict:'FAILED'});
  await availability(meta.id,states('CLEAN'));
  await http('staff',content(meta.id),404); // CLEAN metadata alone does not supply bytes.

  const uploaded=await makeIntent('Synthetic 1x1 Color Sample');
  const route=content(uploaded.id), blobPath=machine(cedar,uploaded.id);
  await availability(uploaded.id,states('PENDING',true));
  await http('staff',route,404);
  await http('scanner',route,403,'PUT',sample);
  assert.deepEqual(await json('staff',route,201,'PUT',sample),{id:uploaded.id,state:'SCANNING'});
  await availability(uploaded.id,states('SCANNING'));
  await http('staff',route,409,'PUT',sample);
  await http('staff',route,404);
  const pending=await json('scanner',queue(cedar),200);
  assert.equal(pending.length,1);
  const {objectVersion}=pending[0];
  assert.match(objectVersion,storageVersion);
  assert.deepEqual(pending,[{
    id:uploaded.id,objectKey:uploaded.objectKey,objectVersion,sha256:hash,sizeBytes:sample.length,mediaType:'image/png',
  }]);
  assert.deepEqual(await json('scanner',queue(willow),200),[]);
  const source=scanSource(cedar,uploaded.id,objectVersion,hash);
  await http('scanner',scanSource(willow,uploaded.id,objectVersion,hash),404);
  await http('scanner',scanSource(cedar,uploaded.id,'pblob:ad760000-0000-4000-8000-000000000099',hash),404);
  await http('scanner',scanSource(cedar,uploaded.id,objectVersion,'c'.repeat(64)),404);
  await http('roleOnly',source,403);
  await http('allowlistOnly',source,403);
  await download('scanner',source);

  const clean={eventId:'qa.blob.clean',verdict:'CLEAN',objectKey:uploaded.objectKey,objectVersion,sha256:hash};
  await http('scanner',blobPath+'/scan-results',204,'POST',clean);
  await http('scanner',blobPath+'/scan-results',204,'POST',clean);
  await availability(uploaded.id,states('CLEAN',false,true));
  assert.deepEqual(await json('scanner',queue(cedar),200),[]);
  await http('scanner',source,404);
  await http(null,route,401);
  await http('scanner',route,403);
  await http('staff',staff(cedar,unrelated)+'/documents/'+uploaded.id+'/content',404);
  await http('staff',staff(willow,foreign)+'/documents/'+uploaded.id+'/content',404);
  await download('staff',route);

  // The scanner's verdict is synthetic; the raster remains inert. A later
  // unsafe exact verdict is sticky, independent of benign replay and retrieval.
  const unsafe={...clean,eventId:'qa.blob.unsupported',verdict:'UNSUPPORTED'};
  await http('scanner',blobPath+'/scan-results',409,'POST',{...unsafe,sha256:'c'.repeat(64)});
  await availability(uploaded.id,states('CLEAN',false,true));
  await http('scanner',blobPath+'/scan-results',204,'POST',unsafe);
  await http('scanner',blobPath+'/scan-results',204,'POST',unsafe);
  await http('scanner',blobPath+'/scan-results',204,'POST',clean);
  await availability(uploaded.id,states('QUARANTINED'));
  await http('staff',route,404);
  await http('scanner',source,404);
  const list=await json('staff',folder+'/documents',200);
  assert.deepEqual(new Map(list.map(v=>[v.id,v])),new Map([
    [meta.id,{id:meta.id,label:'Synthetic External Metadata Only',state:'CLEAN'}],
    [uploaded.id,{id:uploaded.id,label:'Synthetic 1x1 Color Sample',state:'QUARANTINED'}],
  ]));
});

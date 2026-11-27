import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1';
const cedar='ab100000-0000-4000-8000-000000000001', willow='ab100000-0000-4000-8000-000000000002';
const base='/website/homepage', cap=base+'/capabilities', draft=base+'/draft', publish=base+'/publish', withdraw=base+'/withdraw';
const toggle='/modules/website', slug=(school)=>school===cedar?'cedar-school':'willow-school';
const publicPath=(slug)=>'/public/schools/'+slug+'/homepage';
const formPath=(school)=>'/public/schools/'+slug(school)+'/admission-forms';
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const firstBlocks=[
  {kind:'ABOUT',heading:'Synthetic Cedar Introduction',body:'Our school values learning through practice.'},
  {kind:'FAQ',heading:'Frequently asked questions',entries:[{question:'What can families learn here?',answer:'Read about our school offerings.'}]},
  {kind:'ADMISSIONS',heading:'Synthetic application information',body:'View the independent school admission forms.'},
];
const secondBlocks=[{kind:'ABOUT',heading:'Synthetic Unpublished Cedar Revision',body:'A checked draft remains private.'}];
const willowBlocks=[{kind:'ABOUT',heading:'Synthetic Willow Introduction',body:'Willow uses its own homepage.'}];

test('signed isolated homepage review changes only anonymous exact slug publication, not admissions', {timeout:75_000},async()=>{
  const fixture=process.env.EDUVERSE_SMOKE_SCHOOL_HOMEPAGE_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed homepage fixture first.');
  const {tokens}=JSON.parse(await readFile(fixture,'ascii'));
  const actors={author:'registrar',reviewer:'reviewer',brand:'publisher',member:'guardian',willowAuthor:'student'};
  function token(who){
    const raw=tokens?.[actors[who]];
    if(typeof raw!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw))throw new Error('Missing synthetic bearer for '+who);
    return raw;
  }
  const subjects=Object.keys(actors).map(who=>JSON.parse(Buffer.from(token(who).split('.')[1],'base64url')).sub);
  assert.equal(new Set(subjects).size,5);
  assert.ok(subjects.every(v=>uuid.test(v)));
  async function request(who,route,status,method='GET',body){
    const headers=new Headers();
    if(who)headers.set('Authorization','Bearer '+token(who));
    if(body)headers.set('Content-Type','application/json');
    const reply=await fetch(api+route,{
      method,headers,body:body?JSON.stringify(body):undefined,redirect:'error',signal:AbortSignal.timeout(8_000),
    });
    assert.equal(reply.status,status,(who??'anonymous')+' '+method+' '+route);
    if(status>=400)return null;
    if(route.includes('/homepage'))assert.ok(reply.headers.get('cache-control')?.split(',').map(v=>v.trim().toLowerCase()).includes('no-store'));
    return reply.json();
  }
  const req=(who,route,status,method,body,school=cedar)=>request(who,'/schools/'+school+route,status,method,body);
  const publicView=(school,blocks)=>request(null,publicPath(slug(school)),200).then(value=>assert.deepEqual(value,{slug:slug(school),blocks}));
  const admissionFingerprint=async(school,key)=>[
    await request(null,formPath(school),200),
    await request(null,formPath(school)+'/'+key,200),
  ];
  const cedarForm=await admissionFingerprint(cedar,'qa-cedar-intake'), willowForm=await admissionFingerprint(willow,'qa-willow-intake');
  assert.equal(cedarForm[0].length,1);
  assert.equal(willowForm[0].length,1);
  const formsUnchanged=async()=>{
    assert.deepEqual(await admissionFingerprint(cedar,'qa-cedar-intake'),cedarForm);
    assert.deepEqual(await admissionFingerprint(willow,'qa-willow-intake'),willowForm);
  };
  await request(null,publicPath('inactive-synthetic-school'),404);
  await request(null,publicPath('unknown-synthetic-school'),404);
  for(const school of [cedar,willow]){
    await publicView(school,[]);
    assert.deepEqual((await req('author','/modules',200,'GET',undefined,school)).find(v=>v.key==='website'),
      {key:'website',enabled:false,revision:0});
    await req('reviewer',cap,403,'GET',undefined,school);
    await req('reviewer',toggle,403,'PUT',{enabled:true,expectedRevision:0},school);
    await req('author',toggle,200,'PUT',{enabled:true,expectedRevision:0},school);
    assert.deepEqual(await req('reviewer',cap,200,'GET',undefined,school),{enabled:true});
    await publicView(school,[]);
  }
  await req(null,base,401);
  await req('member',cap,403);
  await req('member',base,403);
  await req('brand',base,403);
  await req('willowAuthor',base,403);
  await req('author',base,403,'GET',undefined,willow);
  const writeDraft=(blocks,expectedRevision)=>({blocks,expectedRevision});
  const writePublication=(snapshotId,expectedRevision)=>({snapshotId,expectedRevision});
  const pointer=(revision,draft,published,canDraft,canPublish,canWithdraw)=>({revision,draft,published,canDraft,canPublish,canWithdraw});
  assert.deepEqual(await req('author',base,200),pointer(0,null,null,true,false,false));
  assert.deepEqual(await req('reviewer',base,200),pointer(0,null,null,false,false,false));
  await req('reviewer',draft,403,'PUT',writeDraft(firstBlocks,0));

  for(const blocks of [
    [{...firstBlocks[0],body:'<strong>Synthetic markup</strong>'}],
    [{...firstBlocks[2],body:'Visit https://outside.example.test/admissions'}],
    [{...firstBlocks[2],body:'See outside.example.test'}],
    [{...firstBlocks[2],applyUrl:'https://outside.example.test/admissions'}],
    [{...firstBlocks[1],entries:[{question:'Where?',answer:'Email fake@example.test'}]}],
    [firstBlocks[0],firstBlocks[0]],
  ])await req('author',draft,400,'PUT',writeDraft(blocks,0));
  assert.deepEqual(await req('author',base,200),pointer(0,null,null,true,false,false));

  const first=await req('author',draft,200,'PUT',writeDraft(firstBlocks,0));
  assert.match(first.snapshotId,uuid);
  assert.deepEqual(first,{snapshotId:first.snapshotId,revision:1});
  const firstSnap={id:first.snapshotId,blocks:firstBlocks};
  await req('author',draft,409,'PUT',writeDraft(secondBlocks,0));
  assert.deepEqual(await req('author',base,200),pointer(1,firstSnap,null,true,false,false));
  assert.deepEqual(await req('reviewer',base,200),pointer(1,firstSnap,null,false,true,false));
  await publicView(cedar,[]);
  await formsUnchanged();
  await req('author',publish,409,'PUT',writePublication(first.snapshotId,1));
  await req('reviewer',publish,409,'PUT',writePublication(first.snapshotId,0));
  await req('member',publish,403,'PUT',writePublication(first.snapshotId,1));
  const willowDraft=await req('willowAuthor',draft,200,'PUT',writeDraft(willowBlocks,0),willow);
  assert.match(willowDraft.snapshotId,uuid);
  await req('reviewer',publish,409,'PUT',writePublication(first.snapshotId,1),willow);
  assert.deepEqual(await req('reviewer',publish,200,'PUT',writePublication(willowDraft.snapshotId,1),willow),
    {revision:2,snapshotId:willowDraft.snapshotId});
  await publicView(willow,willowBlocks);
  await publicView(cedar,[]);
  assert.deepEqual(await req('reviewer',publish,200,'PUT',writePublication(first.snapshotId,1)),
    {revision:2,snapshotId:first.snapshotId});
  await publicView(cedar,firstBlocks);
  await publicView(willow,willowBlocks);
  const anonymous=await request(null,publicPath(slug(cedar)),200);
  for(const hidden of [...subjects,cedar,willow,first.snapshotId,willowDraft.snapshotId,'authorSubject','revision','applyUrl','draft']){
    assert.equal(JSON.stringify(anonymous).includes(hidden),false);
  }

  const second=await req('author',draft,200,'PUT',writeDraft(secondBlocks,2));
  assert.match(second.snapshotId,uuid);
  assert.notEqual(second.snapshotId,first.snapshotId);
  assert.deepEqual(await req('reviewer',base,200),pointer(3,{id:second.snapshotId,blocks:secondBlocks},firstSnap,false,true,true));
  await publicView(cedar,firstBlocks);
  await req('reviewer',publish,409,'PUT',writePublication(first.snapshotId,3));
  const branding=await req('brand','/branding',200);
  const brandInput=(publicEnabled,expectedRevision)=>({
    displayName:branding.displayName,brandColor:branding.brandColor,timezone:branding.timezone,locale:branding.locale,
    publicEnabled,expectedRevision,
  });
  await req('reviewer','/branding',403,'PUT',brandInput(false,branding.brandRevision));
  await req('brand','/branding',200,'PUT',brandInput(false,branding.brandRevision));
  await request(null,publicPath(slug(cedar)),404);
  await request(null,formPath(cedar),404);
  await publicView(willow,willowBlocks);
  assert.deepEqual(await admissionFingerprint(willow,'qa-willow-intake'),willowForm);
  assert.deepEqual(await req('reviewer',base,200),pointer(3,{id:second.snapshotId,blocks:secondBlocks},firstSnap,false,false,true));
  await req('reviewer',publish,409,'PUT',writePublication(second.snapshotId,3));
  await req('brand','/branding',200,'PUT',brandInput(true,branding.brandRevision+1));
  await publicView(cedar,firstBlocks);
  await formsUnchanged();
  await req('author',toggle,200,'PUT',{enabled:false,expectedRevision:1});
  await req('reviewer',base,403);
  await publicView(cedar,[]);
  await formsUnchanged();
  await req('author',toggle,200,'PUT',{enabled:true,expectedRevision:2});
  await publicView(cedar,firstBlocks);
  await req('reviewer',withdraw,409,'PUT',writePublication(second.snapshotId,3));
  await req('reviewer',withdraw,409,'PUT',writePublication(first.snapshotId,2));
  assert.deepEqual(await req('reviewer',withdraw,200,'PUT',writePublication(first.snapshotId,3)),{revision:4,snapshotId:null});
  await publicView(cedar,[]);
  await publicView(willow,willowBlocks);
  assert.deepEqual(await req('reviewer',base,200),pointer(4,{id:second.snapshotId,blocks:secondBlocks},null,false,true,false));
  await formsUnchanged();
});

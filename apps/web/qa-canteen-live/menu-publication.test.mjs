import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1';
const cedar='ab100000-0000-4000-8000-000000000001', willow='ab100000-0000-4000-8000-000000000002';
const staff='/canteen', my='/my-canteen', categories=staff+'/categories', staffCap=staff+'/capabilities', memberCap=my+'/capabilities';
const toggle='/modules/canteen';
const category={code:'QA-LUNCH',label:'Synthetic Original Lunch'};
const newLabel='Synthetic Renamed Category';
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed independent canteen publication freezes category, foods and local times for active members', {timeout:75_000}, async()=>{
  const fixture=process.env.EDUVERSE_SMOKE_CANTEEN_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed canteen fixture first.');
  const {tokens}=JSON.parse(await readFile(fixture,'ascii'));
  const slots={manager:'registrar',author:'reviewer',publisher:'publisher',member:'guardian',inactive:'student'};
  function token(actor){
    const raw=tokens?.[slots[actor]];
    if(typeof raw!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw))throw new Error('Missing synthetic bearer for '+actor);
    return raw;
  }
  const subjects=Object.keys(slots).map(actor=>JSON.parse(Buffer.from(token(actor).split('.')[1],'base64url')).sub);
  assert.equal(new Set(subjects).size,5);
  assert.ok(subjects.every(subject=>uuid.test(subject)));
  async function response(actor,path,status,method='GET',body){
    const headers=new Headers();
    if(actor)headers.set('Authorization','Bearer '+token(actor));
    if(body)headers.set('Content-Type','application/json');
    const reply=await fetch(api+path,{
      method,headers,body:body?JSON.stringify(body):undefined,redirect:'error',signal:AbortSignal.timeout(8_000),
    });
    assert.equal(reply.status,status,(actor??'anonymous')+' '+method+' '+path);
    return reply;
  }
  async function req(actor,path,status,method='GET',body,school=cedar){
    const reply=await response(actor,'/schools/'+school+path,status,method,body);
    if(status>=400)return null;
    if(path.startsWith(staff)||path.startsWith(my))assert.equal(reply.headers.get('cache-control'),'no-store');
    return reply.json();
  }
  for(const school of [cedar,willow]){
    assert.deepEqual((await req('manager','/modules',200,'GET',undefined,school)).find(row=>row.key==='canteen'),
      {key:'canteen',enabled:false,revision:0});
    await req('author',staffCap,403,'GET',undefined,school);
    await req('manager',categories,403,'POST',category,school);
    const off=await req('member',memberCap,200,'GET',undefined,school);
    assert.deepEqual(off,{enabled:false,schoolToday:null,disclaimer:off.disclaimer});
    await req('publisher',toggle,403,'PUT',{enabled:true,expectedRevision:0},school);
    await req('manager',toggle,200,'PUT',{enabled:true,expectedRevision:0},school);
  }
  await req(null,memberCap,401);
  const member=await req('member',memberCap,200);
  const {schoolToday,disclaimer}=member;
  assert.match(schoolToday,/^\d{4}-\d{2}-\d{2}$/);
  assert.match(disclaimer,/does not provide allergy, dietary or health information/i);
  assert.deepEqual(member,{enabled:true,schoolToday,disclaimer});
  assert.deepEqual(await req('inactive',memberCap,200),{enabled:false,schoolToday:null,disclaimer});
  assert.deepEqual(await req('inactive',memberCap,200,'GET',undefined,willow),{enabled:false,schoolToday:null,disclaimer});
  const {timezone,guidance}=await req('manager',staffCap,200);
  assert.equal(timezone,'Asia/Kolkata');
  assert.match(guidance,/food names only/i);
  const grants=(canRead,canConfigureCategories,canDraft,canPublish)=>({canRead,canConfigureCategories,canDraft,canPublish,schoolToday,timezone,guidance});
  assert.deepEqual(await req('manager',staffCap,200),grants(false,true,false,false));
  assert.deepEqual(await req('author',staffCap,200),grants(true,false,true,true));
  assert.deepEqual(await req('publisher',staffCap,200),grants(true,false,false,true));
  await req('member',staffCap,403);

  await req('author',categories,403,'POST',category);
  const parent=await req('manager',categories,201,'POST',category);
  const alternate=await req('manager',categories,201,'POST',{code:'QA-ALT',label:'Synthetic Alternate Lunch'});
  const foreign=await req('manager',categories,201,'POST',{...category,label:'Synthetic Other School Lunch'},willow);
  assert.match(parent.id,uuid);
  assert.deepEqual(parent,{id:parent.id,revision:0});
  assert.equal(new Set([parent.id,alternate.id,foreign.id]).size,3);
  await req('manager',categories,409,'POST',{...category,code:'qa-lunch'});
  const base=categories+'/'+parent.id, menu=base+'/menus';
  assert.deepEqual(await req('author',base+'/context',200),{id:parent.id,label:category.label,enabled:true});
  await req('author',base+'/context',404,'GET',undefined,willow);
  await req('member',base+'/context',403);
  await req('manager',menu,403);
  const day=(days)=>new Date(Date.parse(schoolToday+'T00:00:00Z')+days*86_400_000).toISOString().slice(0,10);
  const servingOn=day(3), list=my+'/menus?from='+servingOn+'&to='+servingOn;
  const draft={servingOn,startsAt:'12:10',endsAt:'13:00',foods:['Rice','Lentils']};
  const edit={startsAt:'12:20',endsAt:'13:25',foods:['Rice','Lentils','Carrots'],expectedRevision:0};
  await req('inactive',list,403);
  await req('inactive',list,403,'GET',undefined,willow);
  await req('member',my+'/menus?from='+day(0)+'&to='+day(31),400);
  await req('manager',menu,403,'POST',draft);
  await req('publisher',menu,403,'POST',draft);
  await req('member',menu,403,'POST',draft);
  for(const forbidden of [{price:12},{allergy:'none'},{orderUrl:'https://example.test/'}]){
    await req('author',menu,400,'POST',{...draft,...forbidden});
  }
  const first=await req('author',menu,201,'POST',draft);
  assert.match(first.id,uuid);
  const receipt=(state,revision)=>({id:first.id,state,revision});
  assert.deepEqual(first,receipt('DRAFT',0));
  await req('author',menu,409,'POST',draft);
  const suffix='/'+first.id, exact=menu+suffix, own=my+'/menus'+suffix, state=exact+'/state';
  const transition=(state,expectedRevision)=>({state,expectedRevision});
  const flags=(canEdit,canPublish,canAbandon,canWithdraw)=>({canEdit,canPublish,canAbandon,canWithdraw});
  assert.deepEqual(await req('member',list,200),[]);
  await req('member',own,404);
  assert.deepEqual(await req('author',exact+'/actions',200),flags(true,false,true,false));
  assert.deepEqual(await req('publisher',exact+'/actions',200),flags(false,true,false,false));
  await req('author',state,409,'PUT',transition('PUBLISHED',0));
  await req('publisher',state,409,'PUT',transition('PUBLISHED',1));
  await req('publisher',categories+'/'+alternate.id+'/menus'+suffix+'/state',404,'PUT',transition('PUBLISHED',0));
  await req('publisher',categories+'/'+foreign.id+'/menus'+suffix+'/state',404,'PUT',transition('PUBLISHED',0),willow);
  assert.deepEqual(await req('author',exact,200),{...receipt('DRAFT',0),...draft,timezone,categoryLabel:category.label});
  assert.deepEqual(await req('author',exact,200,'PUT',edit),receipt('DRAFT',1));
  await req('author',state,409,'PUT',transition('PUBLISHED',1));
  assert.deepEqual(await req('publisher',state,200,'PUT',transition('PUBLISHED',1)),receipt('PUBLISHED',2));
  const immutable={id:first.id,servingOn,startsAt:edit.startsAt,endsAt:edit.endsAt,foods:edit.foods,timezone,categoryLabel:category.label,disclaimer};
  assert.deepEqual(await req('member',list,200),[immutable]);
  assert.deepEqual(await req('member',own,200),immutable);
  assert.deepEqual(await req('member',list,200,'GET',undefined,willow),[]);
  await req('member',own,404,'GET',undefined,willow);
  await req('inactive',own,403);
  await req('author',exact,409,'PUT',{...edit,expectedRevision:2,foods:['Potatoes']});
  const omitted=[...subjects,parent.id,foreign.id,'price','orderUrl','allergens','publisherSubject','startsInstant'];
  for(const value of omitted)assert.equal(JSON.stringify(immutable).includes(value),false);

  assert.deepEqual(await req('manager',base,200,'PUT',{label:newLabel,enabled:false,expectedRevision:0}),
    {id:parent.id,revision:1});
  assert.deepEqual(await req('author',base+'/context',200),{id:parent.id,label:newLabel,enabled:false});
  await req('author',menu,409,'POST',{...draft,servingOn:day(4)});
  assert.deepEqual(await req('member',list,200),[immutable]);
  assert.deepEqual(await req('member',own,200),immutable);
  assert.deepEqual(await req('publisher',exact+'/actions',200),flags(false,false,false,true));
  await req('manager',state,403,'PUT',transition('WITHDRAWN',2));
  await req('publisher',state,409,'PUT',transition('WITHDRAWN',1));
  assert.deepEqual(await req('publisher',state,200,'PUT',transition('WITHDRAWN',2)),receipt('WITHDRAWN',3));
  await req('publisher',state,409,'PUT',transition('PUBLISHED',3));
  assert.deepEqual(await req('member',list,200),[]);
  await req('member',own,404);
  const {disclaimer:ignored,...stored}=immutable;
  assert.deepEqual(await req('publisher',exact,200),{...stored,state:'WITHDRAWN',revision:3});
  await response(null,'/public/schools/cedar-school/canteen/menus'+suffix,401);
  await response('member','/public/schools/cedar-school/canteen/menus'+suffix,403);
});

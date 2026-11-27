import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1/schools/';
const cedar='ab100000-0000-4000-8000-000000000001', willow='ab100000-0000-4000-8000-000000000002';
const cap='/operational-checklists/capabilities', templates='/operational-checklists/templates', kind='OPENING';
const toggle='/modules/operational_checklists', template=templates+'/'+kind;
const first='SHARED_AREAS_READY', second='LEARNING_SUPPLIES_READY', nextCode='WORKSPACE_TIDIED';
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed exact routine uses its frozen manifest through check, undo, and terminal close', {timeout:75_000},async()=>{
  const fixture=process.env.EDUVERSE_SMOKE_OPERATIONAL_CHECKLIST_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed operational checklist fixture first.');
  const {tokens}=JSON.parse(await readFile(fixture,'ascii'));
  const slots={admin:'registrar',read:'reviewer',configure:'publisher',mark:'guardian',close:'student'};
  function token(actor){
    const raw=tokens?.[slots[actor]];
    if(typeof raw!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw))throw new Error('Missing synthetic bearer for '+actor);
    return raw;
  }
  const subjects=Object.keys(slots).map(actor=>JSON.parse(Buffer.from(token(actor).split('.')[1],'base64url')).sub);
  assert.equal(new Set(subjects).size,5);
  assert.ok(subjects.every(id=>uuid.test(id)));
  async function req(actor,path,status,method='GET',payload,school=cedar){
    const headers=new Headers();
    if(actor)headers.set('Authorization','Bearer '+token(actor));
    if(payload)headers.set('Content-Type','application/json');
    const reply=await fetch(api+school+path,{
      method,headers,body:payload?JSON.stringify(payload):undefined,redirect:'error',signal:AbortSignal.timeout(8_000),
    });
    assert.equal(reply.status,status,(actor??'anonymous')+' '+method+' '+path);
    if(status>=400)return null;
    if(path.startsWith('/operational-checklists/')){
      assert.ok(reply.headers.get('cache-control')?.split(',').map(value=>value.trim().toLowerCase()).includes('no-store'));
    }
    return reply.json();
  }
  const moduleState=(enabled,expectedRevision)=>({enabled,expectedRevision});
  const revision=(expectedRevision)=>({expectedRevision});
  const save=(itemCodes,expectedRevision)=>({itemCodes,expectedRevision});
  const mark=(state,expectedRevision)=>({state,expectedRevision});
  for(const school of [cedar,willow]){
    assert.deepEqual((await req('admin','/modules',200,'GET',undefined,school)).find(row=>row.key==='operational_checklists'),
      {key:'operational_checklists',enabled:false,revision:0});
    await req('read',cap,403,'GET',undefined,school);
    await req('configure',template,403,'PUT',save([first,second],0),school);
    await req('configure',toggle,403,'PUT',moduleState(true,0),school);
    await req('admin',toggle,200,'PUT',moduleState(true,0),school);
  }
  await req(null,cap,401);
  await req('admin',cap,403);
  const {schoolToday}=await req('read',cap,200);
  assert.match(schoolToday,/^\d{4}-\d{2}-\d{2}$/);
  const flags=(canRead,canConfigure,canComplete,canClose)=>({canRead,canConfigure,canComplete,canClose,schoolToday});
  assert.deepEqual(await req('read',cap,200),flags(true,false,false,false));
  assert.deepEqual(await req('configure',cap,200),flags(false,true,false,false));
  assert.deepEqual(await req('mark',cap,200),flags(false,false,true,false));
  assert.deepEqual(await req('close',cap,200),flags(false,false,false,true));
  for(const actor of ['configure','mark','close'])await req(actor,templates,403);
  assert.deepEqual(await req('read',templates,200),[]);

  const day=(when)=>template+'/days/'+when;
  const today=day(schoolToday), start=today+'/start', close=today+'/close';
  const yesterday=new Date(Date.parse(schoolToday+'T00:00:00Z')-86_400_000).toISOString().slice(0,10);
  const begin=revision(1);
  await req('read',today,404);
  await req('mark',start,404,'PUT',begin);
  await req('read',template,403,'PUT',save([first,second],0));
  await req('configure',template,400,'PUT',{...save([first,second],0),notes:'No custom note fields'});
  await req('configure',template,400,'PUT',save([first,first],0));
  await req('configure',template,400,'PUT',save(['UNREVIEWED_CODE'],0));
  const configured=await req('configure',template,200,'PUT',save([first,second],0));
  assert.match(configured.id,uuid);
  assert.deepEqual(configured,{id:configured.id,revision:1,state:'ACTIVE'});
  const templateRow=(version,revision,state,itemCodes)=>({id:configured.id,kind,version,revision,state,itemCodes});
  assert.deepEqual(await req('read',templates,200),[templateRow(1,1,'ACTIVE',[first,second])]);
  assert.deepEqual(await req('read',templates,200,'GET',undefined,willow),[]);
  await req('read',today,404,'GET',undefined,willow);
  await req('mark',start,404,'PUT',begin,willow);
  await req('mark',day(yesterday)+'/start',409,'PUT',begin);
  await req('mark',start,409,'PUT',revision(2));
  await req('close',start,403,'PUT',begin);

  let release;
  const barrier=new Promise(resolve=>{release=resolve;});
  const opening=[0,1].map(()=>barrier.then(()=>req('mark',start,200,'PUT',begin)));
  release();
  const [opened,retry]=await Promise.all(opening);
  assert.match(opened.id,uuid);
  const receipt=(revision,state='OPEN')=>({id:opened.id,revision,state});
  assert.deepEqual(opened,receipt(1));
  assert.deepEqual(retry,opened);
  const view=(revision,firstChecked,secondChecked,state='OPEN')=>({
    ...receipt(revision,state),kind,day:schoolToday,templateVersion:1,
    items:[{code:first,checked:firstChecked},{code:second,checked:secondChecked}],
  });
  const item=(code)=>today+'/items/'+code;
  assert.deepEqual(await req('read',today,200),view(1,false,false));
  for(const actor of ['configure','mark','close'])await req(actor,today,403);
  await req('close',close,409,'POST',revision(1));
  await req('mark',close,403,'POST',revision(1));
  await req('close',item(first),403,'PUT',mark('CHECKED',1));
  await req('mark',item(first),400,'PUT',{...mark('CHECKED',1),person:'Not accepted'});

  const amendment=await req('configure',template,200,'PUT',save([nextCode],1));
  assert.deepEqual(amendment,{...configured,revision:2});
  assert.deepEqual(await req('configure',template,200,'PUT',save([nextCode],2)),amendment);
  await req('configure',template,409,'PUT',save([first,second],1));
  assert.deepEqual(await req('read',templates,200),[templateRow(2,2,'ACTIVE',[nextCode])]);
  await req('mark',start,409,'PUT',revision(2));
  assert.deepEqual(await req('mark',start,200,'PUT',begin),opened);
  assert.deepEqual(await req('read',today,200),view(1,false,false));
  await req('mark',item(nextCode),404,'PUT',mark('CHECKED',1));

  assert.deepEqual(await req('mark',item(first),200,'PUT',mark('CHECKED',1)),receipt(2));
  await req('mark',item(first),409,'PUT',mark('CHECKED',1));
  assert.deepEqual(await req('mark',item(first),200,'PUT',mark('CHECKED',2)),receipt(2));
  assert.deepEqual(await req('read',today,200),view(2,true,false));
  assert.deepEqual(await req('mark',item(first),200,'PUT',mark('UNCHECKED',2)),receipt(3));
  assert.deepEqual(await req('read',today,200),view(3,false,false));
  await req('close',close,409,'POST',revision(3));
  assert.deepEqual(await req('mark',item(first),200,'PUT',mark('CHECKED',3)),receipt(4));
  assert.deepEqual(await req('mark',item(second),200,'PUT',mark('CHECKED',4)),receipt(5));
  await req('close',close,409,'POST',revision(4));
  assert.deepEqual(await req('close',close,200,'POST',revision(5)),receipt(6,'CLOSED'));
  await req('close',close,409,'POST',revision(6));
  await req('mark',item(second),409,'PUT',mark('UNCHECKED',6));
  const terminal=await req('read',today,200);
  assert.deepEqual(terminal,view(6,true,true,'CLOSED'));
  for(const value of [...subjects,'customer','actor','student','note','person','photos']){
    assert.equal(JSON.stringify(terminal).includes(value),false);
  }

  assert.deepEqual(await req('configure',template+'/retire',200,'POST',revision(2)),
    {id:configured.id,revision:3,state:'RETIRED'});
  await req('configure',template,409,'PUT',save([first],3));
  await req('configure',template+'/retire',409,'POST',revision(3));
  assert.deepEqual(await req('read',templates,200),[templateRow(2,3,'RETIRED',[nextCode])]);
  assert.deepEqual(await req('read',today,200),terminal);
  assert.deepEqual(await req('mark',start,200,'PUT',begin),receipt(6,'CLOSED'));
  await req('read',today,404,'GET',undefined,willow);
});

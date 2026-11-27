import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1';
const cedar='ab100000-0000-4000-8000-000000000001', willow='ab100000-0000-4000-8000-000000000002';
const learner='ac711000-0000-4000-8000-000000000001', unlinked='ac711000-0000-4000-8000-000000000002';
const foreign='ac711000-0000-4000-8000-000000000003', year='ac712000-0000-4000-8000-000000000001';
const modulePath='/modules/recognition', staffCap='/recognition/capabilities', member='/my-recognition', memberCap=member+'/capabilities';
const childPath=(id)=>member+'/children/'+id;
const staffPath=(id)=>'/students/'+id+'/recognition';
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const title='Synthetic Science Club Service', kind='SERVICE';

test('three independent signed actors publish private recognition to current eligible family only', {timeout:75_000}, async()=>{
  const fixture=process.env.EDUVERSE_SMOKE_RECOGNITION_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed recognition fixture first.');
  const {tokens}=JSON.parse(await readFile(fixture,'ascii'));
  const actors=['registrar','reviewer','publisher','guardian','student'];
  function token(actor){
    const raw=tokens?.[actor];
    if(typeof raw!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw))throw new Error('Missing signed synthetic bearer for '+actor);
    return raw;
  }
  const claims=Object.fromEntries(actors.map(actor=>[actor,JSON.parse(Buffer.from(token(actor).split('.')[1],'base64url'))]));
  const subjects=actors.map(actor=>claims[actor].sub);
  assert.equal(new Set(subjects).size,5);
  assert.ok(subjects.every(subject=>uuid.test(subject)));
  async function response(actor,route,status,method='GET',body){
    const headers=new Headers();
    if(actor)headers.set('Authorization','Bearer '+token(actor));
    if(body)headers.set('Content-Type','application/json');
    const reply=await fetch(api+route,{
      method,headers,body:body?JSON.stringify(body):undefined,redirect:'error',signal:AbortSignal.timeout(8_000),
    });
    assert.equal(reply.status,status,(actor??'anonymous')+' '+method+' '+route);
    return reply;
  }
  async function req(actor,path,status,method='GET',body,school=cedar){
    const reply=await response(actor,'/schools/'+school+path,status,method,body);
    if(status===204||status>=400)return null;
    if(path.includes('recognition')&&!path.startsWith('/modules'))assert.equal(reply.headers.get('cache-control'),'no-store');
    return reply.json();
  }
  const family=(canReadSelf,canReadLinkedChildren)=>({canReadSelf,canReadLinkedChildren});
  assert.deepEqual((await req('registrar','/modules',200)).find(row=>row.key==='recognition'),{key:'recognition',enabled:false,revision:0});
  assert.deepEqual(await req('student',memberCap,200),family(false,false));
  assert.deepEqual(await req('guardian',memberCap,200),family(false,false));
  await req('student',member,403);
  await req('registrar',staffCap,403);
  await req('publisher',modulePath,403,'PUT',{enabled:true,expectedRevision:0});
  await req('registrar',modulePath,200,'PUT',{enabled:true,expectedRevision:0});
  await req(null,memberCap,401);
  assert.deepEqual(await req('student',memberCap,200),family(true,false));
  assert.deepEqual(await req('guardian',memberCap,200),family(false,true));
  assert.deepEqual(await req('reviewer',memberCap,200),family(false,false));
  const {schoolToday,titleGuidance}=await req('registrar',staffCap,200);
  assert.match(schoolToday,/^\d{4}-\d{2}-\d{2}$/);
  assert.match(titleGuidance,/positive achievement/i);
  const staff=(canRead,canDraft,canReview,canPublish)=>({canRead,canDraft,canReview,canPublish,schoolToday,titleGuidance});
  assert.deepEqual(await req('registrar',staffCap,200),staff(true,true,true,true));
  assert.deepEqual(await req('reviewer',staffCap,200),staff(true,false,true,true));
  assert.deepEqual(await req('publisher',staffCap,200),staff(true,false,false,true));
  await req('guardian',staffCap,403);

  const base=staffPath(learner);
  const draft={academicYearId:year,title,kind};
  const placement={academicYearId:year,academicYearLabel:'Synthetic academic year',classLabel:'Synthetic class',section:'A'};
  assert.deepEqual(await req('registrar',base+'/draft-context',200),{placements:[placement]});
  await req('publisher',base+'/draft-context',403);
  await req('publisher',base,403,'POST',draft);
  await req('registrar',base,400,'POST',{...draft,score:100});
  await req('registrar',base,400,'POST',{...draft,title:'Synthetic\u2028title'});
  const created=await req('registrar',base,201,'POST',draft);
  assert.match(created.id,uuid);
  const receipt=(state,revision)=>({id:created.id,state,revision});
  const move=(state,expectedRevision)=>({state,expectedRevision});
  const flags=(canApprove,canDecline,canRelease,canWithdraw)=>({canApprove,canDecline,canRelease,canWithdraw});
  assert.deepEqual(created,receipt('DRAFT',0));
  const suffix='/'+created.id, own=member+suffix, child=childPath(learner)+suffix;
  const exact=base+suffix, actions=exact+'/actions', transition=exact+'/state';
  await req('reviewer',staffPath(unlinked)+suffix,404);
  await req('reviewer',staffPath(foreign)+suffix,404,'GET',undefined,willow);
  await req('guardian',exact,403);
  await req('student',own,404);
  await req('guardian',child,404);
  assert.deepEqual(await req('registrar',actions,200),flags(false,false,false,false));
  assert.deepEqual(await req('reviewer',actions,200),flags(true,true,false,false));
  await req('registrar',transition,409,'PUT',move('APPROVED',0));
  await req('publisher',transition,403,'PUT',move('APPROVED',0));
  await req('publisher',transition,409,'PUT',move('RELEASED',0));
  await req('reviewer',transition,409,'PUT',move('APPROVED',1));
  assert.deepEqual(await req('reviewer',transition,200,'PUT',move('APPROVED',0)),receipt('APPROVED',1));
  assert.deepEqual(await req('reviewer',actions,200),flags(false,false,false,false));
  assert.deepEqual(await req('publisher',actions,200),flags(false,false,true,false));
  await req('registrar',transition,409,'PUT',move('RELEASED',1));
  await req('reviewer',transition,409,'PUT',move('RELEASED',1));
  await req('publisher',transition,409,'PUT',move('RELEASED',0));
  assert.deepEqual(await req('student',member,200),[]);
  assert.deepEqual(await req('guardian',childPath(learner),200),[]);

  assert.deepEqual(await req('publisher',transition,200,'PUT',move('RELEASED',1)),receipt('RELEASED',2));
  assert.deepEqual(await req('publisher',actions,200),flags(false,false,false,true));
  const row=await req('student',own,200);
  const {releasedOn}=row;
  assert.match(releasedOn,/^\d{4}-\d{2}-\d{2}$/);
  const minimal={id:created.id,kind,title,recordedOn:schoolToday,releasedOn};
  assert.deepEqual(row,minimal);
  assert.deepEqual(await req('student',member,200),[minimal]);
  assert.deepEqual(await req('guardian',child,200),minimal);
  assert.deepEqual(await req('guardian',childPath(learner),200),[minimal]);
  assert.deepEqual(await req('publisher',exact,200),{
    ...minimal,academicYearLabel:placement.academicYearLabel,classLabel:placement.classLabel,section:placement.section,
    state:'RELEASED',revision:2,
  });
  for(const value of [...subjects,learner,unlinked,foreign,year,'studentId','publisherSubject','download','pdf']){
    assert.equal(JSON.stringify(row).includes(value),false);
  }
  await req('guardian',own,404);
  await req('student',child,404);
  await req('guardian',childPath(unlinked)+suffix,404);
  await req('reviewer',child,404);
  await response(null,'/schools/'+cedar+own,401);
  const lookup='/public/schools/cedar-school/recognition'+suffix;
  await response(null,lookup,401);
  await response('student',lookup,403);
  await response('student','/schools/'+cedar+own+'/pdf',403);
  assert.ok(!(await (await response(null,'/public/schools/cedar-school',200)).text()).includes(title));

  // Create a truly late guardian link through the signed invitation flow.
  // The reviewer token is reused to avoid another test account, and now has
  // family capability, but the previously released record must stay hidden there.
  assert.ok(claims.reviewer.email==='platform@example.test'&&claims.reviewer.email_verified===true,'Synthetic late guardian must have a verified test email.');
  const invitation=await req('registrar','/students/'+learner+'/guardian-invites',201,'POST',{email:'platform@example.test'});
  assert.ok(typeof invitation.token==='string'&&/^[-\w]{43}$/.test(invitation.token),'Synthetic invitation has a valid shape.');
  await req('reviewer','/member-invites/redeem',204,'POST',{token:invitation.token});
  assert.deepEqual(await req('reviewer',memberCap,200),family(false,true));
  assert.deepEqual(await req('reviewer',childPath(learner),200),[]);
  await req('reviewer',child,404);
  assert.deepEqual(await req('guardian',child,200),minimal);

  await req('registrar','/students/'+learner+'/guardians',204,'DELETE',{subject:claims.guardian.sub});
  assert.deepEqual(await req('guardian',memberCap,200),family(false,false));
  await req('guardian',child,404);
  assert.deepEqual(await req('student',own,200),minimal);
  await req('publisher',transition,409,'PUT',move('WITHDRAWN',1));
  assert.deepEqual(await req('publisher',transition,200,'PUT',move('WITHDRAWN',2)),receipt('WITHDRAWN',3));
  assert.deepEqual(await req('publisher',actions,200),flags(false,false,false,false));
  await req('publisher',transition,409,'PUT',move('RELEASED',3));
  await req('student',own,404);
  await req('guardian',child,404);
  await req('reviewer',child,404);
  assert.deepEqual(await req('student',member,200),[]);
});

import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1/schools/';
const cedar='ab100000-0000-4000-8000-000000000001', willow='ab100000-0000-4000-8000-000000000002';
const source='ad741000-0000-4000-8000-000000000001', target='ad741000-0000-4000-8000-000000000002';
const later='ad741000-0000-4000-8000-000000000003', foreignYear='ad741000-0000-4000-8000-000000000004';
const sourceClass='ad742000-0000-4000-8000-000000000001', targetClass='ad742000-0000-4000-8000-000000000002';
const alternate='ad742000-0000-4000-8000-000000000003', otherCohort='ad742000-0000-4000-8000-000000000004';
const laterClass='ad742000-0000-4000-8000-000000000005', foreignClass='ad742000-0000-4000-8000-000000000006';
const learner='ad743000-0000-4000-8000-000000000001', preplaced='ad743000-0000-4000-8000-000000000002';
const conflict='ad743000-0000-4000-8000-000000000003', other='ad743000-0000-4000-8000-000000000004', foreign='ad743000-0000-4000-8000-000000000005';
const cap='/academic-rollover/capabilities', modules='/modules', toggle=modules+'/academic_rollover';
const path=(year,cls)=>'/academic-years/'+year+'/classes/'+cls+'/rollover-preview';
const query=(year,cls)=>'?targetYearId='+year+'&targetClassId='+cls;
const exact=(cohort,id,q,snapshot)=>cohort+'/students/'+id+q+(snapshot?'&expectedSnapshot='+snapshot:'');
const run='/academic-years/'+source+'/students/'+learner+'/promotion';
const history=(id)=>'/students/'+id+'/placements';

test('signed rollover preview is exact and read-only; independent manual promotion invalidates it', {timeout:75_000},async()=>{
  const fixture=process.env.EDUVERSE_SMOKE_ACADEMIC_ROLLOVER_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed rollover fixture first.');
  const {tokens}=JSON.parse(await readFile(fixture,'ascii'));
  const actor={preview:'registrar',noManage:'reviewer',noRead:'publisher',manual:'guardian',member:'student'};
  function token(who){
    const raw=tokens?.[actor[who]];
    if(typeof raw!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw))throw new Error('Missing synthetic bearer for '+who);
    return raw;
  }
  const subjects=Object.keys(actor).map(who=>JSON.parse(Buffer.from(token(who).split('.')[1],'base64url')).sub);
  assert.equal(new Set(subjects).size,5);
  assert.ok(subjects.every(v=>/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/.test(v)));
  async function req(who,route,status,method='GET',body,school=cedar){
    const headers=new Headers();
    if(who)headers.set('Authorization','Bearer '+token(who));
    if(body)headers.set('Content-Type','application/json');
    const reply=await fetch(api+school+route,{
      method,headers,body:body?JSON.stringify(body):undefined,redirect:'error',signal:AbortSignal.timeout(8_000),
    });
    const message=(who??'anonymous')+' '+method+' '+route;
    if(Array.isArray(status)){
      assert.ok(status.includes(reply.status),message+' got '+reply.status);
      // These two undocumented route shapes are intentionally unavailable
      // even when the framework chooses a protected fallback error.
      const denied = await reply.text();
      assert.ok(!/["'](?:students|roster|records|studentId|studentName|counts)["']\s*:/i.test(denied),
        'An unavailable route must not return any learner listing or preview record.');
      for(const privateId of [learner,preplaced,conflict,other,foreign]){
        assert.ok(!denied.includes(privateId),'An unavailable route must not expose a learner identifier.');
      }
      return null;
    }
    assert.equal(reply.status,status,message);
    if(status>=400)return null;
    if(route===cap||route.includes('/rollover-preview')){
      assert.ok(reply.headers.get('cache-control')?.split(',').map(v=>v.trim().toLowerCase()).includes('no-store'));
    }
    return reply.json();
  }
  const cohort=path(source,sourceClass), q=query(target,targetClass), destination={targetYearId:target,targetClassId:targetClass};
  for(const school of [cedar,willow]){
    assert.deepEqual((await req('preview',modules,200,'GET',undefined,school)).find(v=>v.key==='academic_rollover'),
      {key:'academic_rollover',enabled:false,revision:0});
    await req('preview',cap,403,'GET',undefined,school);
    await req('preview',cohort+q,403,'GET',undefined,school);
    await req('preview',toggle,200,'PUT',{enabled:true,expectedRevision:0},school);
    assert.deepEqual(await req('preview',cap,200,'GET',undefined,school),{enabled:true});
  }
  await req(null,cap,401);
  for(const who of ['noManage','noRead','manual','member']){
    await req(who,cap,403);
    await req(who,cohort+q,403);
    await req(who,exact(cohort,learner,q),403);
  }
  await req('preview',cohort+q,404,'GET',undefined,willow);
  await req('preview',path(foreignYear,foreignClass)+q,404);
  await req('preview',cohort+query(target,foreignClass),404);
  await req('preview',cohort+query(target,sourceClass),404);
  await req('preview',cohort+'?targetYearId='+target,400);
  await req('preview',cohort+query('not-a-uuid',targetClass),400);
  await req('preview',cohort+q,[403,405],'POST',destination);
  await req('preview',cohort+'/students'+q,[403,404]);
  await req('preview',exact(cohort,other,q),404);
  await req('preview',exact(cohort,foreign,q),404);
  await req('preview',exact(path(source,otherCohort),learner,q),404);
  await req('preview',exact(cohort,learner,q,'not-a-fingerprint'),400);

  const fields=['counts','policy','schoolToday','snapshot','source','target','targetIsNextYear'];
  const digest=/^[0-9a-f]{64}$/;
  const counts=(total,readyNewPlacement,readyExistingTargetPlacement,alreadyPromoted,otherPromotion,targetClassConflict,targetNotNextYear)=>({
    total,readyNewPlacement,readyExistingTargetPlacement,alreadyPromoted,otherPromotion,targetClassConflict,targetNotNextYear,
  });
  const reason=(reason,canUseManualPromotion,snapshot)=>({reason,canUseManualPromotion,snapshot});
  const initial=await req('preview',cohort+q,200);
  assert.deepEqual(Object.keys(initial).sort(),fields);
  const {snapshot,schoolToday}=initial;
  assert.match(snapshot,digest);
  assert.match(schoolToday,/^\d{4}-\d{2}-\d{2}$/);
  assert.deepEqual(initial,{
    policy:'manual-next-year-v1',snapshot,schoolToday,targetIsNextYear:true,counts:counts(3,1,1,0,0,1,0),
    source:{yearId:source,yearLabel:'Synthetic Source Year',startsOn:'2025-01-01',endsOn:'2025-12-31',
      classId:sourceClass,classLabel:'Synthetic Source Class',section:'A'},
    target:{yearId:target,yearLabel:'Synthetic Target Year',startsOn:'2026-01-01',endsOn:'2026-12-31',
      classId:targetClass,classLabel:'Synthetic Target Class',section:'B'},
  });
  const privacy=(value)=>{
    const text=JSON.stringify(value);
    for(const hidden of [...subjects,learner,preplaced,conflict,other,foreign,'QA-ROLLOVER','Learner','studentId','studentName','roster']){
      assert.equal(text.includes(hidden),false);
    }
  };
  privacy(initial);
  const ready=await req('preview',exact(cohort,learner,q,snapshot),200);
  const existing=await req('preview',exact(cohort,preplaced,q,snapshot),200);
  const collision=await req('preview',exact(cohort,conflict,q,snapshot),200);
  assert.deepEqual(ready,reason('READY_NEW_PLACEMENT',true,snapshot));
  assert.deepEqual(existing,reason('READY_EXISTING_TARGET_PLACEMENT',true,snapshot));
  assert.deepEqual(collision,reason('TARGET_CLASS_CONFLICT',false,snapshot));
  for(const value of [ready,existing,collision])privacy(value);
  const alternateQ=query(later,laterClass), distant=await req('preview',cohort+alternateQ,200);
  assert.equal(distant.targetIsNextYear,false);
  assert.deepEqual(distant.counts,counts(3,0,0,0,0,0,3));
  assert.notEqual(distant.snapshot,snapshot);
  assert.deepEqual(await req('preview',exact(cohort,learner,alternateQ,distant.snapshot),200),
    reason('TARGET_NOT_NEXT_YEAR',false,distant.snapshot));
  await req('preview',exact(cohort,learner,q,distant.snapshot),409);
  assert.equal((await req('preview',cohort+q,200)).snapshot,snapshot);
  assert.deepEqual((await req('preview',history(learner),200)).map(row=>[row.yearId,row.classId]),[[source,sourceClass]]);

  // Independent legacy actor has no preview grant. The preview fingerprint is
  // not sent to the manual endpoint and does not confer the missing grants.
  await req('noManage',run,403,'PUT',destination);
  await req('noRead',run,403,'PUT',destination);
  const promotion=await req('manual',run,200,'PUT',destination);
  assert.deepEqual(await req('manual',run,200,'PUT',destination),promotion);
  await req('manual',run,409,'PUT',{...destination,targetClassId:alternate});
  await req('preview',exact(cohort,learner,q,snapshot),409);
  await req('preview',exact(cohort,preplaced,q,snapshot),409);
  const after=await req('preview',cohort+q,200);
  assert.match(after.snapshot,digest);
  assert.notEqual(after.snapshot,snapshot);
  assert.deepEqual(after.counts,counts(3,0,1,1,0,1,0));
  assert.deepEqual(await req('preview',exact(cohort,learner,q,after.snapshot),200),
    reason('ALREADY_PROMOTED',true,after.snapshot));
  const alternateResult=await req('preview',cohort+query(target,alternate),200);
  assert.deepEqual(await req('preview',exact(cohort,learner,query(target,alternate),alternateResult.snapshot),200),
    reason('OTHER_PROMOTION',false,alternateResult.snapshot));
  privacy(after);
  assert.deepEqual((await req('preview',history(learner),200)).map(row=>[row.yearId,row.classId]),
    [[target,targetClass],[source,sourceClass]]);
});

import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1/schools/';
const cedar='ab100000-0000-4000-8000-000000000001', willow='ab100000-0000-4000-8000-000000000002';
const op='ac701000-0000-4000-8000-000000000001', otherOp='ac701000-0000-4000-8000-000000000002';
const modules='/modules', toggle=modules+'/surveys', staff='/staff-surveys', my='/my-staff-surveys';
const discovery=staff+'/capabilities';
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const draft={
  title:'Synthetic School Work Survey',
  questions:[
    {prompt:'Which training time is preferable?',choices:['Early','Late']},
    {prompt:'Which workshop format is preferable?',choices:['Written','Live','Recorded']},
  ],
};

test('signed role separation and whole closed-sparse suppression keep staff ballots confidential', {timeout:75_000}, async()=>{
  const fixture=process.env.EDUVERSE_SMOKE_STAFF_SURVEYS_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed staff survey fixture first.');
  const {tokens}=JSON.parse(await readFile(fixture,'ascii'));
  const aliases={admin:'registrar',results:'reviewer',author:'publisher',respondent:'guardian',peer:'student'};
  function bearer(actor){
    const raw=tokens?.[aliases[actor]];
    if(typeof raw!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw))throw new Error('Missing signed synthetic bearer for '+actor);
    return raw;
  }
  const subjects=Object.keys(aliases).map(actor=>JSON.parse(Buffer.from(bearer(actor).split('.')[1],'base64url')).sub);
  assert.equal(new Set(subjects).size,5);
  assert.ok(subjects.every(subject=>uuid.test(subject)));
  async function req(actor,school,path,status,method='GET',body){
    const headers=new Headers();
    if(actor)headers.set('Authorization','Bearer '+bearer(actor));
    if(body)headers.set('Content-Type','application/json');
    const reply=await fetch(api+school+path,{
      method,headers,body:body?JSON.stringify(body):undefined,redirect:'error',signal:AbortSignal.timeout(8_000),
    });
    assert.equal(reply.status,status,(actor??'anonymous')+' '+method+' '+path);
    if(status>=400)return null;
    if(path.startsWith(staff)||path.startsWith(my))assert.equal(reply.headers.get('cache-control'),'no-store');
    return reply.json();
  }
  const local=(actor,path,status,method,body)=>req(actor,cedar,path,status,method,body);
  const enable=(enabled,expectedRevision)=>({enabled,expectedRevision});
  for(const school of [cedar,willow]){
    assert.deepEqual((await req('admin',school,modules,200)).find(row=>row.key==='surveys'),
      {key:'surveys',enabled:false,revision:0});
    await req('author',school,discovery,403);
    await req('results',school,discovery,403);
    await req('respondent',school,my,403);
    await req('author',school,toggle,403,'PUT',enable(true,0));
    await req('admin',school,toggle,200,'PUT',enable(true,0));
  }
  await local(null,discovery,401);
  await local('admin',discovery,403);
  const cap=await local('author',discovery,200);
  const {privacyNotice,authorGuidance}=cap;
  assert.match(privacyNotice,/confidential, not anonymous/i);
  assert.match(privacyNotice,/prevent duplicate responses/i);
  assert.match(authorGuidance,/school work only/i);
  const flags=(canManage,canRespond,canReadResults)=>({canManage,canRespond,canReadResults,privacyNotice,authorGuidance});
  assert.deepEqual(cap,flags(true,false,false));
  assert.deepEqual(await local('results',discovery,200),flags(false,false,true));
  assert.deepEqual(await local('respondent',discovery,200),flags(false,true,false));
  assert.deepEqual(await local('peer',discovery,200),flags(false,true,false));

  await local('results',staff,403,'POST',draft);
  await local('respondent',staff,403,'POST',draft);
  const proposal=await local('author',staff,201,'POST',draft);
  assert.match(proposal.id,uuid);
  const workflow=(state,revision)=>({id:proposal.id,state,revision});
  const state=(value,expectedRevision)=>({state:value,expectedRevision});
  assert.deepEqual(proposal,workflow('DRAFT',0));
  const authorView=staff+'/'+proposal.id, own=my+'/'+proposal.id, change=authorView+'/state', results=authorView+'/results';
  const respond=own+'/responses';
  await local('respondent',own,404);
  assert.deepEqual(await local('respondent',my,200),[]);
  await local('results',results,404);
  await local('author',results,403);
  await local('results',authorView,403);
  await local('respondent',authorView,403);
  await local('results',change,403,'PUT',state('OPEN',0));
  const submission={operationId:op,picks:[0,2]};
  await local('respondent',respond,404,'POST',submission);

  assert.deepEqual(await local('author',change,200,'PUT',state('OPEN',0)),workflow('OPEN',1));
  await local('results',results,404);
  await local('author',authorView,409,'PUT',{...draft,expectedRevision:1});
  await local('author',respond,403,'POST',submission);
  await local('results',respond,403,'POST',submission);
  await local('admin',respond,403,'POST',submission);
  await req('author',willow,authorView,404);
  await req('results',willow,results,404);
  await req('respondent',willow,respond,404,'POST',submission);
  assert.deepEqual(await local('respondent',my,200),[{id:proposal.id,title:draft.title}]);

  const ballot=(state,submitted)=>({
    id:proposal.id,title:draft.title,state,submitted,questions:state==='OPEN'?draft.questions:[],privacyNotice,
  });
  assert.deepEqual(await local('respondent',own,200),ballot('OPEN',false));
  assert.deepEqual(await local('peer',own,200),ballot('OPEN',false));
  await local('respondent',respond,400,'POST',{operationId:op,picks:[0]});
  await local('respondent',respond,400,'POST',{operationId:op,picks:[0,3]});
  await local('respondent',respond,400,'POST',{...submission,note:'Not a choice'});
  assert.deepEqual(await local('respondent',respond,201,'POST',submission),{submitted:true});
  assert.deepEqual(await local('respondent',respond,200,'POST',submission),{submitted:true});
  await local('respondent',respond,409,'POST',{...submission,picks:[1,2]});
  await local('respondent',respond,409,'POST',{...submission,operationId:otherOp});
  assert.deepEqual(await local('respondent',own,200),ballot('OPEN',true));
  assert.deepEqual(await local('peer',own,200),ballot('OPEN',false));
  await local('results',results,404);

  assert.deepEqual(await local('author',change,200,'PUT',state('CLOSED',1)),workflow('CLOSED',2));
  await local('author',change,409,'PUT',state('OPEN',2));
  await local('author',results,403);
  await local('respondent',results,403);
  await req('results',willow,results,404);
  const sparse={
    id:proposal.id,title:draft.title,privacyNotice,
    questions:draft.questions.map(({prompt},questionIndex)=>({questionIndex,prompt,status:'SUPPRESSED',counts:null})),
  };
  assert.deepEqual(await local('results',results,200),sparse);
  assert.deepEqual(await local('respondent',my,200),[]);
  assert.deepEqual(await local('respondent',own,200),ballot('CLOSED',true));
  assert.deepEqual(await local('peer',own,200),ballot('CLOSED',false));
  assert.deepEqual(await local('respondent',respond,200,'POST',submission),{submitted:true});
  await local('peer',respond,409,'POST',{...submission,operationId:otherOp});
  await local('respondent',respond,409,'POST',{...submission,picks:[1,2]});
  assert.deepEqual(await local('author',authorView,200),{...workflow('CLOSED',2),...draft});
  assert.deepEqual(await local('results',results,200),sparse);

  const surfaces=JSON.stringify([sparse,ballot('CLOSED',true),{submitted:true}]);
  for(const value of [...subjects,op,otherOp,'respondent','picks','submittedAt','ballotId','total','segments']){
    assert.equal(surfaces.includes(value),false);
  }
  await local('admin',toggle,200,'PUT',enable(false,1));
  await local('results',results,403);
  await local('respondent',respond,403,'POST',submission);
});

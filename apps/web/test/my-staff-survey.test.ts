import { test } from 'node:test';
import assert from 'node:assert/strict';
import { ballotContainsPicks,mySurveyBallot,mySurveyQuery,mySurveyReceipt,orderedMySurveys } from '../lib/my-staff-survey-contracts.ts';
import { openMySurvey,sealMySurvey,staffBallotDigest } from '../lib/my-staff-survey-ticket.ts';
const school='4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const other='18fb5383-c059-4782-b33f-052a73d8f850';
const id='9466c052-ec4a-435e-90a3-000000000001';
const operation='9466c052-ec4a-435e-90a3-000000000002';
const raw={id,title:'Synthetic workplace habits',state:'OPEN',submitted:false,privacyNotice:'Confidential, not anonymous.',
  questions:[{prompt:'Review speed?',choices:['Slower','Faster']},{prompt:'Meeting length?',choices:['Shorter','Current','Longer']}]};
test('one numbered choice per exact immutable ballot and changed order changes its digest',()=>{
  const ballot=mySurveyBallot.parse(raw);
  assert.equal(ballotContainsPicks(ballot.questions,[1,0]),true);
  for(const wrong of [[],[1],[1,3],[1.1,0],[-1,0],[1,0,2]])assert.equal(ballotContainsPicks(ballot.questions,wrong),false);
  assert.notEqual(staffBallotDigest(ballot),staffBallotDigest({...ballot,questions:[...ballot.questions].reverse()}));
  assert.equal(mySurveyBallot.safeParse({...raw,questions:[{prompt:'Same?',choices:['Yes','YES']}]}).success,false);
});
test('closed ballots and receipts cannot expose selected answers or respondent identifiers',()=>{
  const source={...raw,state:'CLOSED',submitted:true,questions:[]};
  assert.deepEqual(mySurveyBallot.parse({...source,respondent:'ignored',picks:[1,0]}),source);
  assert.deepEqual(mySurveyReceipt.parse({submitted:true,picks:[1,0],identity:'ignored'}),{submitted:true});
  assert.equal(mySurveyBallot.safeParse({...source,questions:raw.questions}).success,false);
  assert.equal(orderedMySurveys([{id}],id),false);
  assert.equal(mySurveyQuery.safeParse({survey:id,picks:'1,0'}).success,false);
});
test('exact reviewed operation is opaque and bound to school and current staff session',async()=>{
  const key=new Uint8Array(32).fill(70);
  const review={kind:'review',survey:id,operation,picks:[1,0]} as const;
  const value=await sealMySurvey(key,'one',school,{...review,picks:[...review.picks]});
  assert.ok(!value.includes(id)&&!value.includes(operation)&&!value.includes('[1,0]'));
  assert.deepEqual(await openMySurvey(key,'one',school,value),review);
  assert.equal(await openMySurvey(key,'another',school,value),null);
  assert.equal(await openMySurvey(key,'one',other,value),null);
});

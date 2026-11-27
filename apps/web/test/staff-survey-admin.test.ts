import assert from 'node:assert/strict';
import test from 'node:test';
import {STAFF_SURVEY_MANAGE,STAFF_SURVEY_RESPOND,STAFF_SURVEY_RESULTS,staffSurveyGrants} from '../lib/staff-survey-capability-contracts.ts';
import {sameSurveyContent,sameSurveyReview,staffSurveyDraft,staffSurveyResults,staffSurveyResultsPath,staffSurveyTransition,
  surveyChangeTarget} from '../lib/staff-survey-admin-contracts.ts';

const id='df62e984-fa6c-4982-b3e2-77385dae6ac7',school='0a30c4a2-9d34-4df3-9c46-d34b2e50a024';
const draft={title:'Fictional staff survey',questions:[{prompt:'Meeting cadence?',choices:['Daily','Weekly']}]};
const reviewer={...draft,id,state:'DRAFT' as const,revision:0};
const item={prompt:'Fictional meeting cadence',questionIndex:0,status:'AVAILABLE',counts:[
  {choiceIndex:0,count:6,label:'Daily'},{choiceIndex:1,count:5,label:'Weekly'},{choiceIndex:2,count:0,label:'Monthly'}]};
const suppressed={questionIndex:1,prompt:'Fictional equipment timing',status:'SUPPRESSED',counts:null};
const result={id,title:draft.title,privacyNotice:'Confidential, not anonymous.',questions:[item,suppressed]};
test('author, optional respondents and results readers have independent effective rights',()=>{
  const flags={canManage:true,canRespond:true,canReadResults:true,privacyNotice:'Notice',authorGuidance:'Guidance'};
  assert.deepEqual(staffSurveyGrants([STAFF_SURVEY_MANAGE],flags),{canManage:true,canRespond:false,canReadResults:false});
  assert.deepEqual(staffSurveyGrants([STAFF_SURVEY_RESPOND,STAFF_SURVEY_RESULTS],{...flags,canRespond:false}),
    {canManage:false,canRespond:false,canReadResults:true});
  assert.throws(()=>staffSurveyResultsPath(school,'../../results'));
});
test('survey drafts contain only bounded ordered choice questions and state changes are monotonic',()=>{
  assert.equal(staffSurveyDraft.safeParse(draft).success,true);
  assert.equal(staffSurveyDraft.safeParse({...draft,title:'Unsafe\u2028break'}).success,false);
  assert.equal(staffSurveyDraft.safeParse({...draft,questions:[{prompt:'When?',choices:['Now',' now ']}]}).success,false);
  assert.equal(staffSurveyDraft.safeParse({...draft,questions:[]}).success,false);
  assert.equal(staffSurveyTransition.safeParse({state:'CLOSED',expectedRevision:Number.MAX_SAFE_INTEGER}).success,false);
  assert.deepEqual(['DRAFT','OPEN','CLOSED'].map(state=>surveyChangeTarget(state as 'DRAFT'|'OPEN'|'CLOSED')),['OPEN','CLOSED',null]);
  assert.equal(sameSurveyContent(draft,{...draft,questions:[{...draft.questions[0],choices:['Weekly','Daily']}]}),false);
  assert.equal(sameSurveyReview(reviewer,{...reviewer,revision:1}),false);
});
test('closed results retain only labelled authorized counts and cannot render under-threshold facets',()=>{
  const parsed=staffSurveyResults.parse({...result,total:11,ballots:[{actor:'Fictional staff member'}],
    questions:[item,{...suppressed,hiddenValues:[1,1,1]}]});
  assert.equal('total' in parsed,false);
  assert.equal('ballots' in parsed,false);
  assert.equal('hiddenValues' in parsed.questions[1],false);
  assert.equal(parsed.questions[1].counts,null);
  assert.equal(staffSurveyResults.safeParse({...result,questions:[{...item,counts:[item.counts[0],{...item.counts[1],count:4}]}]}).success,false);
  assert.equal(staffSurveyResults.safeParse({...result,questions:[{...item,counts:[item.counts[0],{...item.counts[1],count:0}]}]}).success,false);
  assert.equal(staffSurveyResults.safeParse({...result,questions:[item,{...suppressed,counts:item.counts}]}).success,false);
});

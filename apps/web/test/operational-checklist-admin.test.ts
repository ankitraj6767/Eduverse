import assert from 'node:assert/strict';
import test from 'node:test';
import {CHECKLIST_CLOSE,CHECKLIST_CONFIGURE,CHECKLIST_READ,operationalChecklistGrants} from '../lib/operational-checklist-capability-contracts.ts';
import {checklistAdminConfiguration,checklistAdminPath,isClosableChecklistDay,sameChecklistDay,sameChecklistTemplate}
  from '../lib/operational-checklist-admin-contracts.ts';
import {operationalChecklistDay,operationalChecklistTemplate} from '../lib/operational-checklist-day-contracts.ts';

const school='8cf3f079-16e8-4ea3-a7e8-15aa87f6551f',id='a8617d8e-72c2-48b3-a9a6-b2116913a656',day='2090-01-10';
const codes=['WORKSPACE_TIDIED','NEXT_DAY_SETUP_READY'];
const template=operationalChecklistTemplate.parse({id,kind:'CLOSING',revision:2,version:2,state:'ACTIVE',itemCodes:codes});
const run=operationalChecklistDay.parse({id,kind:'CLOSING',day,templateVersion:1,state:'OPEN',revision:4,
  items:codes.map(code=>({code,checked:true}))});
test('effective configuration, routine read, completion and terminal close grants stay independent',()=>{
  const flags={canRead:true,canConfigure:true,canComplete:true,canClose:true,schoolToday:day};
  assert.deepEqual(operationalChecklistGrants([CHECKLIST_CONFIGURE],flags),{canRead:false,canConfigure:true,canComplete:false,canClose:false});
  assert.deepEqual(operationalChecklistGrants([CHECKLIST_READ,CHECKLIST_CLOSE],flags),{canRead:true,canConfigure:false,canComplete:false,canClose:true});
  assert.equal(operationalChecklistGrants([CHECKLIST_READ,CHECKLIST_CLOSE],{...flags,canClose:false}).canClose,false);
});
test('only exact bounded unique neutral codes and current revision can form a template review',()=>{
  assert.equal(checklistAdminConfiguration.safeParse({expectedRevision:0,itemCodes:codes}).success,true);
  for(const itemCodes of [[],['WORKSPACE_TIDIED','WORKSPACE_TIDIED'],['person name'],['unknown field']]){
    assert.equal(checklistAdminConfiguration.safeParse({expectedRevision:0,itemCodes}).success,false);
  }
  assert.equal(sameChecklistTemplate(template,{...template,itemCodes:[...template.itemCodes].reverse()}),false);
  assert.equal(sameChecklistTemplate(template,{...template,version:1}),false);
  assert.equal(sameChecklistTemplate(template,{...template,state:'RETIRED'}),false);
});
test('close can only review current fully checked open manifest and exact version',()=>{
  assert.equal(isClosableChecklistDay(run,day),true);
  assert.equal(isClosableChecklistDay(run,'2090-01-11'),false);
  assert.equal(isClosableChecklistDay({...run,state:'CLOSED'},day),false);
  assert.equal(isClosableChecklistDay({...run,items:[...run.items,{code:'SHARED_AREAS_READY',checked:false}]},day),false);
  assert.equal(sameChecklistDay(run,{...run,revision:5}),false);
  assert.equal(sameChecklistDay(run,{...run,templateVersion:2}),false);
  assert.throws(()=>checklistAdminPath(school,{kind:'BAD' as 'OPENING',day}));
});

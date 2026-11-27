import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import test from 'node:test';
import {checklistCodeLabels,checklistDayPath,operationalChecklistDay,operationalChecklistDayChoice,operationalChecklistKind,operationalChecklistTemplates,
  type ChecklistDaySelection} from '../lib/operational-checklist-day-contracts.ts';
import {openOperationalChecklistDay,sealOperationalChecklistDay} from '../lib/operational-checklist-day-ticket.ts';

const id='e2b560e9-d725-4763-a365-000000000008';
const day='2026-11-27';
const code='SHARED_AREAS_READY';
const kind='OPENING';
const record={id,kind,day,templateVersion:2,state:'OPEN',revision:4,items:[{code,checked:false}]};

test('checklist scopes accept only fixed routine codes and exact dates',()=>{
  assert.deepEqual(operationalChecklistKind.options,['OPENING','CLOSING','FACILITY_READINESS','SUPPLIES_REVIEW']);
  assert.equal(checklistCodeLabels[code],'Shared areas ready');
  assert.equal(checklistDayPath(id,kind,day),'/workspace/'+id+'/operational-checklists/OPENING/'+day);
  for(const raw of [{kind:'WORKFLOW',day},{kind,day:'2026-02-30'},{kind,day,student:'private'},{kind,day:[day,day]}])
    assert.equal(operationalChecklistDayChoice.safeParse(raw).success,false);
});

test('day projections are minimal, bounded and reject unsafe extra or duplicate records',()=>{
  assert.deepEqual(operationalChecklistDay.parse(record),record);
  for(const unsafe of [{...record,student:'hidden'},{...record,items:[{code,checked:false,actor:'hidden'}]},
    {...record,items:[{code,checked:false},{code,checked:true}]},{...record,state:'CLOSED'},
    {...record,items:[]},{...record,items:[{code:'CUSTOM_MESSAGE',checked:true}]}])
    assert.equal(operationalChecklistDay.safeParse(unsafe).success,false);
  const row={id,kind,revision:2,version:2,state:'ACTIVE',itemCodes:[code]};
  assert.equal(operationalChecklistTemplates.safeParse([row]).success,true);
  assert.equal(operationalChecklistTemplates.safeParse([row,row]).success,false);
});

test('review binds original current school day, item, explicit undo, actor and exact revision',async()=>{
  const key=randomBytes(32);
  const scope={school:id,kind,day} as const;
  const choice:ChecklistDaySelection={operation:'item',id,revision:4,code,state:'UNCHECKED'};
  const ticket=await sealOperationalChecklistDay(key,'synthetic-a',scope,choice);
  assert.equal(ticket.includes(id),false);
  assert.deepEqual(await openOperationalChecklistDay(key,'synthetic-a',ticket),{scope,choice});
  assert.equal(await openOperationalChecklistDay(key,'synthetic-b',ticket),null);
  assert.equal(await openOperationalChecklistDay(randomBytes(32),'synthetic-a',ticket),null);
  assert.equal(await openOperationalChecklistDay(key,'synthetic-a',ticket+'tampered'),null);
});

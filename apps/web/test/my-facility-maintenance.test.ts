import { test } from 'node:test';
import assert from 'node:assert/strict';
import { canCancelMyMaintenance, chooseMyMaintenance, myMaintenanceCaps, myMaintenanceItem, myMaintenanceQuery,
  myMaintenanceReceipt, orderedMyMaintenance, physicalMaintenanceSummary } from '../lib/my-facility-maintenance-contracts.ts';
import { sealMyMaintenance, openMyMaintenance } from '../lib/my-facility-maintenance-ticket.ts';
const school='4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const other='18fb5383-c059-4782-b33f-052a73d8f850';
const category='09cbfc22-552a-4300-9ec3-000000000001';
const facility='cb0670ce-3647-4a76-8cbd-000000000001';
const id='45c8dee2-3dc9-47a2-9ae3-000000000001';
const operation='45c8dee2-3dc9-47a2-9ae3-000000000002';
const report={id,kind:'LIGHTING',summary:'Loose lamp housing',state:'OPEN',revision:0,reportedAt:'2026-11-27T12:00:00.012Z',changedAt:'2026-11-27T12:00:00.013Z'};
test('physical summary is a bounded single plain line and response projections omit actor data',()=>{
  assert.equal(physicalMaintenanceSummary.parse(' Loose lamp housing '),'Loose lamp housing');
  for(const s of [' ', 'First\nSecond', 'First\u2028Second', '\u200fHidden', 'x'.repeat(121)])
    assert.equal(physicalMaintenanceSummary.safeParse(s).success,false);
  assert.deepEqual(myMaintenanceItem.parse({...report,reporter:'do not project'}),report);
  assert.deepEqual(myMaintenanceReceipt.parse({...report,actor:'ignored'}),{id,state:'OPEN',revision:0});
  assert.equal(orderedMyMaintenance([report],id),false);
});
test('report capability is independent and only a reviewed exact OPEN report may cancel',()=>{
  assert.equal(myMaintenanceCaps.parse({canReport:false,canRead:true,canManage:true}).canReport,false);
  const item=myMaintenanceItem.parse(report);
  assert.equal(canCancelMyMaintenance(item),true);
  assert.equal(canCancelMyMaintenance({...item,state:'TRIAGED',revision:1}),false);
  assert.equal(canCancelMyMaintenance({...item,state:'OPEN',revision:1}),false);
  assert.equal(chooseMyMaintenance.safeParse({school,target:{category,facility,email:'not a field'}}).success,false);
  assert.equal(myMaintenanceQuery.safeParse({category,facility,request:id}).success,false);
});
test('same-operation review seals exact school, category, facility and summary to the session',async()=>{
  const key=new Uint8Array(32).fill(68);
  const change={kind:'review-report',category,facility,operation,issue:'LIGHTING',summary:report.summary} as const;
  const sealed=await sealMyMaintenance(key,'one',school,change);
  assert.ok(!sealed.includes(facility)&&!sealed.includes(operation)&&!sealed.includes(report.summary));
  assert.deepEqual(await openMyMaintenance(key,'one',school,sealed),change);
  assert.equal(await openMyMaintenance(key,'another',school,sealed),null);
  assert.equal(await openMyMaintenance(key,'one',other,sealed),null);
});

import assert from 'node:assert/strict';
import {test} from 'node:test';
import {MAINTENANCE_MANAGE,MAINTENANCE_READ,maintenanceMatchesRevision,maintenanceReviewedRevision,maintenanceStaffGrants,nextMaintenanceStates,
  sameMaintenanceReview,staffMaintenanceHomeQuery,staffMaintenanceInput,staffMaintenancePath,staffMaintenanceReceipt,staffMaintenanceRequest}
  from '../lib/staff-maintenance-contracts.ts';
const school='d4e0ccbe-3865-4336-8c1d-8dd59c2cbef7',category='46022a8c-f3f7-44e6-a846-430e5447e70a',
  facility='b4c7274b-5dea-4239-a878-d646570955dd',id='11286635-08ba-45f0-8b7f-3c69369ec6c1';
const row={id,kind:'LIGHTING' as const,summary:'Synthetic physical issue',state:'OPEN' as const,revision:0,
  reportedAt:'2026-11-27T10:00:00Z',changedAt:'2026-11-27T10:00:00Z'};
test('independent maintenance queue and manager grants are never inferred',()=>{
  const caps={canRead:true,canManage:true,canReport:true};
  assert.deepEqual(maintenanceStaffGrants(['facilities.read','facilities.manage','facilities.maintenance.report'],caps),
    {canRead:false,canManage:false});
  assert.deepEqual(maintenanceStaffGrants([MAINTENANCE_READ],caps),{canRead:true,canManage:false});
  assert.deepEqual(maintenanceStaffGrants([MAINTENANCE_MANAGE],caps),{canRead:false,canManage:true});
});
test('maintenance transitions and exact revisions match legal backend paths',()=>{
  assert.deepEqual(nextMaintenanceStates('OPEN'),['TRIAGED','DECLINED']);
  assert.deepEqual(nextMaintenanceStates('TRIAGED'),['IN_PROGRESS','DECLINED']);
  assert.deepEqual(nextMaintenanceStates('IN_PROGRESS'),['RESOLVED']);
  for(const state of ['RESOLVED','DECLINED','CANCELLED'] as const)assert.deepEqual(nextMaintenanceStates(state),[]);
  assert(maintenanceMatchesRevision('DECLINED',2));
  assert(!maintenanceMatchesRevision('OPEN',1));
  assert(!maintenanceReviewedRevision.safeParse('01').success);
  assert(!staffMaintenanceInput.safeParse({state:'CANCELLED',expectedRevision:0}).success);
  assert(!staffMaintenanceInput.safeParse({state:'RESOLVED',expectedRevision:3}).success);
});
test('exact physical issue DTO and mutation receipt expose no actor or booking information',()=>{
  assert(staffMaintenanceRequest.safeParse(row).success);
  assert(!staffMaintenanceRequest.safeParse({...row,reporterSubject:'excluded'}).success);
  assert(!staffMaintenanceRequest.safeParse({...row,summary:'two\nlines'}).success);
  assert(!staffMaintenanceReceipt.safeParse({id,state:'TRIAGED',revision:1,summary:'excluded'}).success);
  assert(staffMaintenanceReceipt.safeParse({id,state:'TRIAGED',revision:1}).success);
  assert(!sameMaintenanceReview(row,{...row,revision:1}));
  assert(!staffMaintenanceHomeQuery.safeParse({category}).success);
  assert.equal(staffMaintenancePath({school,category,facility},id),
    '/workspace/'+school+'/facility-maintenance/'+category+'/'+facility+'/'+id);
});

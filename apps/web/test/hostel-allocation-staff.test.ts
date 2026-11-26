import assert from 'node:assert/strict';
import {test} from 'node:test';
import {hostelAvailableBed,hostelStaffAllocation,hostelStaffAllocationQuery,staffHostelAllocationPath,matchesHostelBed,matchesReviewedStudent}
  from '../lib/hostel-allocation-staff-contracts.ts';
const buildingId='98860f5e-978f-4196-8f8f-6fb4826ecbbe',roomId='7ba31d41-22c5-42a7-8806-629b53fe7beb',
  bedId='ba932ea2-df27-4291-945e-02d5d8621672',id='c089d38f-caf6-4480-ac74-d78afff60a1a';
const bed={buildingId,roomId,bedId,buildingLabel:'North Hall',roomLabel:'Room 12',bedCode:'B-10'};
const row={...bed,id,allocatedOn:'2026-11-26',releasedOn:null,active:true};
test('staff boarding data is strictly minimal and chronological',()=>{
  assert(hostelAvailableBed.safeParse(bed).success);
  assert(!hostelAvailableBed.safeParse({...bed,resident:'undisclosed synthetic resident'}).success);
  assert(!hostelAvailableBed.safeParse({...bed,roomLabel:'room\u0000'}).success);
  assert(hostelStaffAllocation.safeParse(row).success);
  assert(hostelStaffAllocation.safeParse({...row,active:false,releasedOn:'2026-11-26'}).success);
  assert(!hostelStaffAllocation.safeParse({...row,active:false}).success);
  assert(!hostelStaffAllocation.safeParse({...row,active:true,releasedOn:'2026-11-26'}).success);
  assert(!hostelStaffAllocation.safeParse({...row,active:false,releasedOn:'2026-11-25'}).success);
});
test('review compares every identity and shown label, and rejects a changed learner revision',()=>{
  assert(matchesHostelBed(bed,{...bed}));
  assert(!matchesHostelBed(bed,{...bed,roomLabel:'Renamed'}));
  assert(!matchesHostelBed(bed,{...bed,buildingId:id}));
  assert(!matchesHostelBed(bed,{...bed,bedId:id}));
  const learner={displayName:'Synthetic Learner',studentNumber:'FIX-001',revision:1};
  assert(matchesReviewedStudent(learner,{...learner}));
  assert(!matchesReviewedStudent(learner,{...learner,revision:2}));
  assert(!matchesReviewedStudent(learner,{...learner,studentNumber:'FIX-002'}));
});
test('available bed cursors and selection are exact and independent',()=>{
  assert.equal(staffHostelAllocationPath(id,roomId,{bed:bedId,after:buildingId}),
    '/workspace/'+id+'/students/'+roomId+'/hostel?after='+buildingId+'&bed='+bedId);
  assert(!hostelStaffAllocationQuery.safeParse({bed:[bedId,id]}).success);
  assert(!hostelStaffAllocationQuery.safeParse({after:'OTHER'}).success);
});

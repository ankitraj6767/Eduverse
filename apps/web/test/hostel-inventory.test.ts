import assert from 'node:assert/strict';
import {test} from 'node:test';
import {HOSTEL_READ,HOSTEL_MANAGE,hostelCreate,hostelBed,hostelRoom,hostelUpdate,hostelView,hostelInventoryPath,hostelPathParts,
  hostelScopeMatches,hostelPermissions} from '../lib/hostel-inventory-contracts.ts';
const school='2c624e20-de4c-4b62-a609-01fd1ca6f6a0',building='188d31c3-30fc-47a8-a3af-04d4c520f800',room='c5efffc2-64a2-48f5-941a-eefdc9c69800';
const bed={id:'836fe27e-a88d-4222-9ecf-fa8e8f5a450d',buildingId:building,roomId:room,active:true,revision:0,code:'B-01'};
test('hostel read and manage capabilities are independent and intersect actual membership',()=>{
  assert.deepEqual(hostelPermissions([HOSTEL_MANAGE],{canRead:true,canManage:true}),{canRead:false,canManage:true});
  assert.deepEqual(hostelPermissions([HOSTEL_READ],{canRead:true,canManage:true}),{canRead:true,canManage:false});
  assert.deepEqual(hostelPermissions([HOSTEL_READ,HOSTEL_MANAGE],{canRead:false,canManage:false}),{canRead:false,canManage:false});
});
test('exact path and validation do not accept alternate ancestry or private payload fields',()=>{
  assert.equal(hostelInventoryPath(school,[building,room],{includeInactive:true,after:bed.id}),
    '/workspace/'+school+'/hostel-inventory/'+building+'/'+room+'?includeInactive=true&after='+bed.id);
  assert(!hostelView.safeParse({includeInactive:['true','true']}).success);
  assert(!hostelPathParts.safeParse([building,room,bed.id,'anything']).success);
  assert(hostelScopeMatches(hostelBed.parse(bed),[building,room],false));
  assert(!hostelScopeMatches(bed,[school,room],false));
  assert(!hostelScopeMatches(bed,[building,school],false));
  assert(!hostelScopeMatches({...bed,active:false},[building,room],false));
  assert(hostelScopeMatches({...bed,active:false},[building,room],true));
  assert(!hostelBed.safeParse({...bed,resident:'synthetic excluded field'}).success);
  assert(!hostelRoom.safeParse({id:room,buildingId:building,label:'Room',active:true,revision:0,code:'R-1',floorLabel:'1',capacity:31}).success);
});
test('strict floor, capacity, code and revision validation preserves reviewed bounds',()=>{
  const value={code:'  rm-01  ',label:'  Room 1 ',floorLabel:' Level 1 ',capacity:'30'};
  assert.deepEqual(hostelCreate.room.parse(value),{code:'RM-01',label:'Room 1',floorLabel:'Level 1',capacity:30});
  for(const capacity of ['','0','01','31','12.0','2e1',' NaN ',' 1 '])assert(!hostelCreate.room.safeParse({...value,capacity}).success);
  for(const floorLabel of ['','a'.repeat(41),'first\u0000floor'])assert(!hostelCreate.room.safeParse({...value,floorLabel}).success);
  assert(!hostelCreate.bed.safeParse({code:'bad/code'}).success);
  assert.deepEqual(hostelUpdate.bed.parse({active:'inactive',expectedRevision:'0'}),{active:false,expectedRevision:0});
  assert(!hostelUpdate.bed.safeParse({active:'active',expectedRevision:String(Number.MAX_SAFE_INTEGER)}).success);
});

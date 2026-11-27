import { test } from 'node:test';
import assert from 'node:assert/strict';
import { memberRecognitionCaps,memberRecognitionItem,memberRecognitionQuery,orderedRecognitionPage } from '../lib/member-recognition-contracts.ts';
import { openMemberRecognition,sealMemberRecognition } from '../lib/member-recognition-ticket.ts';

const school='4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const other='18fb5383-c059-4782-b33f-052a73d8f850';
const child='f4140406-c255-4030-832e-9e09760a5dbc';
const record='fdaa2f4c-1464-4c38-b356-000000000001';
const item={id:record,kind:'TEAMWORK',title:'Shared project contribution <strong>fixture</strong>',recordedOn:'2026-11-26',releasedOn:'2026-11-27'};
test('private released projection contains no identities, placement, or administrative data',()=>{
  assert.deepEqual(memberRecognitionItem.parse({...item,studentId:child,author:'not projected',classLabel:'not projected'}),item);
  assert.equal(memberRecognitionItem.safeParse({...item,kind:'BEHAVIOR'}).success,false);
  assert.equal(memberRecognitionItem.safeParse({...item,title:'first\nsecond'}).success,false);
  assert.equal(memberRecognitionItem.safeParse({...item,releasedOn:null}).success,false);
  assert.equal(orderedRecognitionPage([item],record),false);
});
test('student and verified guardian discovery are independent; raw child/record selection is denied',()=>{
  assert.deepEqual(memberRecognitionCaps.parse({canReadSelf:false,canReadLinkedChildren:true,studentId:child}),
    {canReadSelf:false,canReadLinkedChildren:true});
  assert.equal(memberRecognitionQuery.safeParse({child,record}).success,false);
});
test('exact child and release identifiers remain opaque and are bound to a school and session',async()=>{
  const key=new Uint8Array(32).fill(71);
  const selected={kind:'detail',owner:{kind:'child',child},record} as const;
  const ticket=await sealMemberRecognition(key,'first',school,selected);
  assert.ok(!ticket.includes(child)&&!ticket.includes(record));
  assert.deepEqual(await openMemberRecognition(key,'first',school,ticket),selected);
  assert.equal(await openMemberRecognition(key,'other',school,ticket),null);
  assert.equal(await openMemberRecognition(key,'first',other,ticket),null);
});

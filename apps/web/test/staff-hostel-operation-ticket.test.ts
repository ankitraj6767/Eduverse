import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import test from 'node:test';
import {EncryptJWT} from 'jose';
import {openOwnHostelOperation,sealOwnHostelOperation} from '../lib/staff-hostel-operation-ticket.ts';
import type {HostelMarkInstruction} from '../lib/hostel-attendance-contracts.ts';

const school='a650cefc-5bdf-47e6-ba0f-5fc67ab7385c',building='2f272503-2059-4001-bac0-f2e87001ecaf',
  room='a536d584-276c-4b00-b56f-2437ff1f8f3b',allocation='17429cad-fca1-48db-acae-74c2d80e2180',
  operationId='9bfe365d-b016-48c6-89cf-f4ab3004c1ee';
const scope={school,building,room},token='isolated-source-only-test-marker';
const original:HostelMarkInstruction={status:'ABSENT',operationId,expectedDay:'2026-11-27'};
const key=new Uint8Array(32).fill(37);

test('uncertain hostel operation ticket is opaque and binds exact authorized session and room',async()=>{
  const ticket=await sealOwnHostelOperation(key,token,scope,allocation,original);
  for(const value of [token,allocation,room,original.status,original.operationId,original.expectedDay])assert.ok(!ticket.includes(value));
  assert.deepEqual(await openOwnHostelOperation(key,token,scope,ticket),{allocation,original});
  for(const altered of [{...scope,school:operationId},{...scope,building:operationId},{...scope,room:operationId}])
    assert.equal(await openOwnHostelOperation(key,token,altered,ticket),null);
  assert.equal(await openOwnHostelOperation(key,token+'-new',scope,ticket),null);
  assert.equal(await openOwnHostelOperation(new Uint8Array(32).fill(19),token,scope,ticket),null);
  const segments=ticket.split('.');
  segments[3]=(segments[3][0]==='a'?'b':'a')+segments[3].slice(1);
  assert.equal(await openOwnHostelOperation(key,token,scope,segments.join('.')),null);
});

test('wrong purpose, expired lifetime and non-exact decrypted scope are rejected',async()=>{
  const now=Math.floor(Date.now()/1000),binding=createHash('sha256').update(token).digest('hex');
  const fixture=async(aud:string,issued:number,expires:number,extra={})=>new EncryptJWT({
    scope,allocation,original,binding,...extra,
  }).setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web').setAudience(aud)
    .setIssuedAt(issued).setExpirationTime(expires).encrypt(key);
  const purpose='eduverse-staff-original-hostel-attendance';
  for(const bad of [
    await fixture('eduverse-hostel-member-selection',now,now+600),
    await fixture(purpose,now-700,now+60),
    await fixture(purpose,now,now+601),
    await fixture(purpose,now,now+600,{scope:{...scope,status:original.status}}),
    'x'.repeat(1537),
  ])assert.equal(await openOwnHostelOperation(key,token,scope,bad),null);
});

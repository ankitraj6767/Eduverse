import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {test} from 'node:test';
import {compileFunction} from 'node:vm';
import ts from 'typescript';
import * as contracts from '../lib/facility-contracts.ts';
import * as owner from '../lib/facility-own-upcoming.ts';
import * as moveTickets from '../lib/facility-reschedule-ticket.ts';
import * as moveContracts from '../lib/facility-reschedule-contracts.ts';

const id=(n:number)=>'836fe27e-a88d-4222-9ecf-'+String(n).padStart(12,'0');
const selection='A'.repeat(30)+'..'+'A'.repeat(30)+'.'+'A'.repeat(30)+'.'+'A'.repeat(30);
const site='https://synthetic.example.test';
const query={school:id(1),category:id(2),facility:id(3),from:'2099-11-01',to:'2099-11-07',selection};
const booked={id:id(4),startsAt:'2099-11-03T10:00:00+05:30',endsAt:'2099-11-03T11:00:00+05:30',
  timezone:'Asia/Kolkata',state:'BOOKED',revision:0};
const request={...query,reservation:booked.id};
const initialCaps={canReadCatalogue:false,canManageCatalogue:false,canReadReservations:false,canBook:true,
  canManageReservations:false,schoolToday:query.from,timezone:booked.timezone};
const headers={'Cache-Control':'no-store'};
const deps=createRequire(import.meta.url);
type Operation={method:string;path:string};
function moduleFor<T>(file:string,mocks:Record<string,unknown>):T{
  const source=new URL(file,import.meta.url);
  const compiled=ts.transpileModule(readFileSync(source,'utf8'),{
    fileName:source.pathname,reportDiagnostics:true,compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS,ignoreDeprecations:'6.0'},
  });
  assert.deepEqual(compiled.diagnostics,[]);
  const exports={};
  compileFunction(compiled.outputText,['require','exports'])((name:string)=>{
    if(Object.hasOwn(mocks,name))return mocks[name];
    if(name==='zod'||name==='node:crypto')return deps(name);
    throw Error('Unexpected fixture import '+name);
  },exports);
  return exports as T;
}
function fixture({dropped=false,hasMember=true,validOrigin=true,wrongRoom=false,unverified=false,
  sessionChanged=false,managerOnly=false,manual=false}:{
    dropped?:boolean;hasMember?:boolean;validOrigin?:boolean;wrongRoom?:boolean;unverified?:boolean;
    sessionChanged?:boolean;managerOnly?:boolean;manual?:boolean;
  }={}){
  const trace:Operation[]=[], seals:unknown[]=[],sent:unknown[]=[],moveSeals:unknown[]=[];
  let calls=0,reads=0;
  const change={kind:'cancel',category:query.category,facility:query.facility,reservation:booked.id,expectedRevision:0} as const;
  const mocks={
    'next/headers':{headers:async()=>new Headers({origin:validOrigin?site:'https://other.example.test'})},
    '../../../../lib/api':{
      memberships:async()=>hasMember?[{id:query.school}]:[],
      ApiError:class extends Error {},
      response:async(path:string)=>{
        trace.push({method:'GET',path});
        if(path.endsWith('/capabilities'))return Response.json({...initialCaps,canBook:!(dropped&&++reads===2)}, {headers});
        return Response.json({schoolId:query.school,categoryId:query.category,facilityId:query.facility,
          from:query.from,to:query.to,windowTimezone:booked.timezone,reservations:[booked]},
        {status:unverified?206:200,headers});
      },
    },
    '../../../../lib/auth':{
      appOrigin:()=>site,key:()=>new Uint8Array(32),sessionToken:async()=>{
        if(sessionChanged&&++calls===3)return 'different-session';
        return 'fictional-booker';
      },
    },
    '../../../../lib/facility-contracts':contracts,'../../../../lib/facility-own-upcoming':owner,
    '../../../../lib/facility-reschedule-contracts':moveContracts,
    '../../../../lib/facility-reschedule-ticket':{...moveTickets,sealFacilityMove:async(_key:unknown,token:string,value:unknown)=>{
      assert.equal(token,'fictional-booker');moveSeals.push(value);return selection;
    }},
    '../../../../lib/facility-time':{},
    '../../../../lib/facility-api':{
      getFacilityCapabilities:async()=>managerOnly?{...initialCaps,canBook:false,canManageReservations:true}:initialCaps,
      submitFacilityChange:async(_token:string,_school:string,input:unknown)=>{
        sent.push(input);
        return {id:booked.id,revision:1};
      },
    },
    '../../../../lib/facility-ticket':{
      openFacility:async(_key:unknown,_sealed:string,_token:string,_school:string)=>currentReview?
        {kind:manual?'review':'own-cancellation-review',change}:
        {kind:'reservation-form',action:'book',exact:{category:query.category,facility:wrongRoom?id(99):query.facility}},
      sealFacility:async(_key:unknown,token:string,school:string,choice:unknown)=>{
        assert.equal(token,'fictional-booker');assert.equal(school,query.school);seals.push(choice);
        return selection;
      },
    },
  };
  let currentReview=false;
  const preparation=moduleFor<typeof import('../app/workspace/[schoolId]/facilities/own-upcoming-action.ts')>(
    '../app/workspace/[schoolId]/facilities/own-upcoming-action.ts',mocks);
  const actions=moduleFor<typeof import('../app/workspace/[schoolId]/facilities/actions.ts')>(
    '../app/workspace/[schoolId]/facilities/actions.ts',mocks);
  return {trace,seals,sent,moveSeals,change,prepare:preparation.prepareOwnUpcomingCancellation,prepareMove:preparation.prepareOwnUpcomingReschedule,check:preparation.checkOwnUpcomingReservations,
    confirm:async(confirmed:boolean)=>{currentReview=true;return actions.confirmFacilityChange({school:query.school,selection,confirmed});}};
}

test('own row prepares only after exact private native read and recheck, with no mutation',async()=>{
  const f=fixture();
  assert.deepEqual(await f.prepare(request),{kind:'ready',selection,row:booked});
  const capabilities='/api/v1/schools/'+query.school+'/facilities/capabilities';
  assert.deepEqual(f.trace,[capabilities,owner.ownUpcomingPath(query),capabilities].map(path=>({method:'GET',path})));
  assert.deepEqual(f.seals,[{kind:'own-cancellation-review',change:f.change}]);
  assert.deepEqual(f.sent,[]);
  const list=fixture();
  assert.equal((await list.check(query)).kind,'verified');
  assert.deepEqual(list.seals,[]);
});

test('unverified lists, absent rows, room, session and current grant are unavailable, with no seal or write',async()=>{
  const invalid=[
    [fixture({unverified:true}),request],
    [fixture(),{...request,reservation:id(9)}],
    [fixture({wrongRoom:true}),request],
    [fixture({dropped:true}),request],
    [fixture({sessionChanged:true}),request],
    [fixture({hasMember:false}),request],
    [fixture({validOrigin:false}),request],
  ] as const;
  for(const [f,input] of invalid){
    assert.deepEqual(await f.prepare(input),{kind:'unavailable'});
    assert.deepEqual(f.sent,[]);
    assert.deepEqual(f.seals,[]);
  }
  assert.equal(invalid[2][0].trace.length,0);
  assert.equal(invalid[5][0].trace.length,0);
  assert.equal(invalid[6][0].trace.length,0);
});

test('explicit own confirmation keeps book grant, exact revision and receipt; no manager fallback',async()=>{
  const owner=fixture();
  assert.equal((await owner.confirm(false)).kind,'denied');
  assert.deepEqual(owner.sent,[]);
  assert.deepEqual(await owner.confirm(true),{kind:'saved',id:booked.id,revision:1,message:'Reservation cancelled.'});
  assert.deepEqual(owner.sent,[owner.change]);
  const changed=fixture({managerOnly:true});
  assert.equal((await changed.confirm(true)).kind,'denied');
  assert.deepEqual(changed.sent,[]);
  const existing=fixture({managerOnly:true,manual:true});
  assert.equal((await existing.confirm(true)).kind,'saved');
  assert.deepEqual(existing.sent,[existing.change]);
});

test('reschedule source selection is sealed only after exact owned upcoming row and all existing current scope checks',async()=>{
  const f=fixture(),ready=await f.prepareMove(request);
  assert.equal(ready.kind,'ready');
  if(ready.kind!=='ready')assert.fail('Expected exact own move selection');
  assert.equal(ready.href,moveContracts.facilityMovePath(query.school,selection));
  assert.deepEqual(f.moveSeals,[{kind:'source',scope:{school:query.school,category:query.category,facility:query.facility,reservation:booked.id},
    source:{startsAt:booked.startsAt,endsAt:booked.endsAt,timezone:booked.timezone}}]);
  assert.deepEqual(f.sent,[]);
  const absent=fixture();
  assert.deepEqual(await absent.prepareMove({...request,reservation:id(9)}),{kind:'unavailable'});
  assert.deepEqual(absent.moveSeals,[]);
  const revoked=fixture({dropped:true});
  assert.deepEqual(await revoked.prepareMove(request),{kind:'unavailable'});
  assert.deepEqual(revoked.moveSeals,[]);
});

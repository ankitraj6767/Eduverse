import assert from 'node:assert/strict';
import {createHash,randomBytes} from 'node:crypto';
import {EncryptJWT} from 'jose';
import test from 'node:test';
import {verifyKnownPromotionLink} from '../lib/known-promotion-link.ts';
import {placementProvenancePath} from '../lib/placement-provenance-contracts.ts';
import {sealPlacementProvenance} from '../lib/placement-provenance-ticket.ts';

const id=(n:number)=>'f86b0000-0000-4000-8000-'+String(n).padStart(12,'0');
const source={school:id(1),student:id(2),year:id(3),cls:id(4)};
const target={...source,year:id(5),cls:id(6)};
const grants=['placement_provenance.read','academics.manage','students.read'];
const token='synthetic known-pair bearer',origin='https://fictional.example';
const expected='/api/v1/schools/'+source.school+'/academic-years/'+source.year+'/classes/'+source.cls+
  '/students/'+source.student+'/placement-provenance/promotion-link/'+target.year+'/'+target.cls;
const stamp='2031-05-06T10:20:30.123456+05:30';
const unavailable={kind:'unavailable'};
const good=(value:string|null)=>Response.json({promotionRecordedAt:value},{headers:{'Cache-Control':'no-store'}});

async function fixture(options:{targetScope?:typeof source,targetActor?:string,body?:()=>Response,
  expiredTarget?:boolean,targetExpiresSoon?:boolean,requestOrigin?:string|null,current?:(call:number)=>string|null,membership?:(call:number)=>{id:string,permissions:string[]}[]}={}){
  const key=randomBytes(32),calls:string[]=[];
  const sourceTicket=await sealPlacementProvenance(key,token,source);
  const other=options.targetScope??target;
  const now=Math.floor(Date.now()/1000);
  const targetDeadline=options.targetExpiresSoon?(now+5)*1000:null;
  const otherTicket=options.expiredTarget||options.targetExpiresSoon?await new EncryptJWT({actor:createHash('sha256').update(token).digest('hex'),scope:other})
    .setProtectedHeader({alg:'dir',enc:'A256GCM'}).setIssuer('eduverse-web').setAudience('eduverse-placement-provenance-v1')
    .setIssuedAt(options.expiredTarget?now-600:now-60).setExpirationTime(options.expiredTarget?now-30:now+5).encrypt(key):await sealPlacementProvenance(key,options.targetActor??token,other);
  const targetLink=origin+placementProvenancePath(source.school,otherTicket);
  let tokens=0,members=0;
  return {calls,sourceTicket,targetLink,targetDeadline,run: (link=targetLink,ticket=sourceTicket)=>verifyKnownPromotionLink({
    key:()=>key,origin:()=>origin,requestOrigin:async()=>options.requestOrigin===undefined?origin:options.requestOrigin,currentToken:async()=>{tokens++;return options.current?options.current(tokens):token;},
    memberships:async value=>{assert.equal(value,token);calls.push('memberships');members++;
      return options.membership?options.membership(members):[{id:source.school,permissions:grants}];},
    read:async(path,value)=>{assert.equal(value,token);assert.equal(path,expected);calls.push(path);return (options.body??(()=>good(stamp)))();},
  },source.school,ticket,link)};
}

test('exact two existing selected tickets read one native pair and preserve only stored timestamp or explicit null',async()=>{
  for(const value of [stamp,null]){
    const f=await fixture({body:()=>good(value)});
    const result=await f.run();assert.equal(result.kind,'observed');
    if(result.kind==='observed'){assert.equal(result.promotionRecordedAt,value);assert.ok(result.remainingMs>0&&result.remainingMs<=60_000);assert.ok(result.deadline<=Date.now()+60_000);}
    assert.deepEqual(f.calls,['memberships',expected,'memberships']);
  }
});
test('reject invalid pasted origins and routes without navigation, discovery, membership or point calls',async()=>{
  const f=await fixture();
  for(const link of [f.targetLink.replace(origin,'https://other.example'),f.targetLink+'&page=1',f.targetLink+'&selection=abc',
    f.targetLink+'#extra',f.targetLink.replace('/academics/placement-provenance','/academics/promotion'),
    f.targetLink.replace(source.school,id(9)),f.targetLink.replace('selection=','selection=wrong')]){
    assert.deepEqual(await f.run(link),unavailable);
  }
  assert.deepEqual(await f.run(f.targetLink,f.sourceTicket+'x'),unavailable);
  assert.deepEqual(f.calls,[]);
});
test('reject another learner, school, same year or bearer-bound target before any product API',async()=>{
  for(const settings of [{targetScope:{...target,student:id(9)}},{targetScope:{...target,school:id(9)}},
    {targetScope:{...target,year:source.year}},{targetActor:'other synthetic session'},{expiredTarget:true}]){
    const f=await fixture(settings);assert.deepEqual(await f.run(),unavailable);assert.deepEqual(f.calls,[]);
  }
});
test('denial, incomplete or non-private reply cannot certify stored absence',async()=>{
  for(const body of [
    ()=>new Response(null,{status:404}),()=>new Response(null,{status:403}),
    ()=>Response.json({promotionRecordedAt:null}),()=>Response.json({promotionRecordedAt:null},{status:206,headers:{'Cache-Control':'no-store'}}),
    ()=>Response.json({promotionRecordedAt:null},{headers:{'Cache-Control':'no-store','Content-Range':'items 0-0/1'}}),
    ()=>Response.json({promotionRecordedAt:null,student:'hidden'},{headers:{'Cache-Control':'no-store'}}),
    ()=>Response.json({promotionRecordedAt:'2031-01-01T12:00:00'},{headers:{'Cache-Control':'no-store'}}),
    ()=>new Response('{"promotionRecordedAt":null,"promotionRecordedAt":null}',{headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
    ()=>new Response('x'.repeat(513),{headers:{'Cache-Control':'no-store','Content-Type':'application/json'}}),
  ]){
    const f=await fixture({body});assert.deepEqual(await f.run(),unavailable);assert.deepEqual(f.calls,['memberships',expected]);
  }
});
test('each literal effective grant is required before dispatch and after response; late bearer rotation retires evidence',async()=>{
  for(const late of [false,true])for(const grant of grants){
    const f=await fixture({membership:call=>[{id:source.school,permissions:late&&call===1?grants:grants.filter(x=>x!==grant)}]});
    assert.deepEqual(await f.run(),unavailable);
    assert.deepEqual(f.calls,late?['memberships',expected,'memberships']:['memberships']);
  }
  const f=await fixture({current:call=>call<=3?token:'rotated token'});
  assert.deepEqual(await f.run(),unavailable);assert.deepEqual(f.calls,['memberships',expected]);
});

test('reject missing or mismatched action Origin even with a valid same-origin pasted selection',async()=>{
  for(const requestOrigin of [null,'https://other.example',origin+'/']){
    const f=await fixture({requestOrigin});assert.deepEqual(await f.run(),unavailable);assert.deepEqual(f.calls,[]);
  }
});
test('display deadline is bounded by original destination ticket expiry rather than renewed on read',async()=>{
  const f=await fixture({targetExpiresSoon:true});
  const result=await f.run();
  assert.equal(result.kind,'observed');
  if(result.kind==='observed'){
    assert.ok(f.targetDeadline!==null);
    assert.equal(result.deadline,f.targetDeadline);
    assert.ok(result.remainingMs>0&&result.remainingMs<=5_000);
  }
});

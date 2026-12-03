import assert from 'node:assert/strict';
import {once} from 'node:events';
import {createServer} from 'node:http';
import {test} from 'node:test';
import {eventPublicationRevision,eventUuidPredecessor,matchPublishedEvent,readEventPublication,UnverifiedEventPublication}
  from '../lib/event-publication-check.ts';

const id='cc4a9913-00c8-4eb4-9800-d72258d39ea7', date='2025-11-05';
const expected={event:id,on:date,revision:1};
const row={id,kind:'EVENT' as const,state:'PUBLISHED' as const,startsOn:date,revision:1,title:'Fictional trip'};

test('exact adjacent UUID lookup and an explicit safe reviewed revision',()=>{
  assert.equal(eventUuidPredecessor(id),'cc4a9913-00c8-4eb4-9800-d72258d39ea6');
  assert.equal(eventUuidPredecessor('00100000-0000-0000-0000-000000000000'),'000fffff-ffff-ffff-ffff-ffffffffffff');
  assert.equal(eventUuidPredecessor('00000000-0000-0000-0000-000000000000'),null);
  assert.equal(eventUuidPredecessor('invalid'),null);
  for(const raw of ['0','01',' 1','-1','9007199254740992',['1','2'],undefined])assert.equal(eventPublicationRevision(raw),null);
  assert.equal(eventPublicationRevision('9007199254740991'),Number.MAX_SAFE_INTEGER);
});

test('a neighboring row, duplicate rows, closure, old day, withdrawal or cancellation never substitute for publication',()=>{
  assert.deepEqual(matchPublishedEvent([row],expected),{kind:'published',event:row});
  for(const sample of [[],[row,row],[{...row,startsOn:'2025-11-04'}],[{...row,id:'neighbor'}]])
    assert.deepEqual(matchPublishedEvent(sample,expected),{kind:'absent'});
  assert.deepEqual(matchPublishedEvent([{...row,kind:'CLOSURE'}],expected),{kind:'absent'});
  for(const state of ['DRAFT','PUBLISHED','CANCELLED'] as const)
    assert.deepEqual(matchPublishedEvent([{...row,state,revision:2}],expected),{kind:'changed'});
});

const headers={'Content-Type':'application/json'};
test('no partial, unbounded, non-JSON or invalid UTF-8 response can furnish event details',async()=>{
  for(const res of [
    new Response(JSON.stringify([row]),{status:206,headers}),
    new Response(JSON.stringify([row]),{headers:{...headers,'Content-Range':'anything'}}),
    new Response(JSON.stringify([row]),{headers:{'Content-Type':'text/plain'}}),
    new Response(Uint8Array.of(255),{headers}),
    new Response(JSON.stringify('x'.repeat(8192)),{headers}),
    new Response('{',{headers}),
  ])await assert.rejects(readEventPublication(res,raw=>raw),UnverifiedEventPublication);
  assert.deepEqual(await readEventPublication(new Response(JSON.stringify([row]),{headers}),raw=>raw),[row]);
});

test('ordinary loopback date-filtered UUID order reads one exact stored event without writing',async()=>{
  let items=[row,{...row,id:'ffffffff-ffff-4fff-8fff-ffffffffffff',title:'Neighbor event'}];
  const trace:string[]=[];
  const server=createServer((req,res)=>{
    const url=new URL(req.url??'/','http://127.0.0.1');trace.push(req.method+' '+url.pathname);
    const from=url.searchParams.get('from'),to=url.searchParams.get('to'),after=url.searchParams.get('after')??'';
    assert(from&&to);
    assert.equal(url.searchParams.get('limit'),'1');
    res.writeHead(200,{...headers,'Cache-Control':'no-store'});
    res.end(JSON.stringify(items.filter(item=>item.startsOn>=from&&item.startsOn<=to&&item.id>after)
      .sort((a,b)=>a.id.localeCompare(b.id)).slice(0,1)));
  });
  server.listen(0,'127.0.0.1'); await once(server,'listening');
  const address=server.address();assert(address&&typeof address!=='string');
  const path='/api/v1/schools/fictional/calendar-events';
  const lookup=async()=>{
    const response=await fetch('http://127.0.0.1:'+address.port+path+'?'+new URLSearchParams({
      from:date,to:date,after:eventUuidPredecessor(id)??'',limit:'1',
    }),{cache:'no-store'});
    return readEventPublication(response,raw=>matchPublishedEvent(raw as typeof items,expected));
  };
  try{
    assert.deepEqual(await lookup(),{kind:'published',event:row});
    items=[items[1]];
    assert.deepEqual(await lookup(),{kind:'absent'});
    assert.deepEqual(trace,['GET '+path,'GET '+path]);
  }finally{await new Promise<void>(resolve=>server.close(()=>resolve()));}
});

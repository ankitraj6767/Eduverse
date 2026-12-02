import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {once} from 'node:events';
import {test} from 'node:test';
import {permitsRouteDayHandoff,readServiceDayBody,samePublishedRoute,serviceDayRecords,UnverifiedServiceDay} from '../lib/transport-service-day-policy.ts';

const day='2026-11-26';
const pickup={id:'pickup',serviceOn:day,direction:'PICKUP' as const,state:'READY'};
const dropOff={id:'dropoff',serviceOn:day,direction:'DROP_OFF' as const,state:'CANCELLED'};
const all=[pickup,dropOff];
const headers={'Content-Type':'application/json','Cache-Control':'no-store'};

test('existing route view alone is insufficient; assigned route is never widened to broad trip management',()=>{
  assert(!permitsRouteDayHandoff('ordinary',false,false));
  assert(!permitsRouteDayHandoff('assigned',false,false));
  assert(permitsRouteDayHandoff('ordinary',false,true));
  assert(permitsRouteDayHandoff('ordinary',true,false));
  assert(permitsRouteDayHandoff('assigned',true,false));
  assert(!permitsRouteDayHandoff('assigned',true,true));
  assert(!permitsRouteDayHandoff('assigned',false,true));
});

test('hold a route-day reading when the exact route was changed or archived during the read',()=>{
  const current={id:'route',state:'PUBLISHED' as const,revision:2};
  assert(samePublishedRoute(current,current));
  for(const row of [{...current,id:'other'},{...current,state:'ARCHIVED' as const},{...current,revision:3}])
    assert(!samePublishedRoute(current,row));
});

test('visible pickup and drop-off are separate scoped facts; stale, multiple or duplicate rows cannot masquerade as current',()=>{
  assert.deepEqual(serviceDayRecords([],day),{pickup:null,dropOff:null});
  assert.deepEqual(serviceDayRecords([dropOff],day),{pickup:null,dropOff});
  assert.deepEqual(serviceDayRecords([dropOff,pickup],day),{pickup,dropOff});
  for(const rows of [[{...pickup,serviceOn:'2026-11-27'}],[pickup,{...pickup,id:'other'}],[pickup,{...dropOff,id:pickup.id}],
    [...all,{...pickup,id:'third'}]])assert.throws(()=>serviceDayRecords(rows,day),UnverifiedServiceDay);
});

test('no result from partial, non-JSON or oversized response',async()=>{
  for(const response of [
    new Response(JSON.stringify(all),{status:206,headers}),
    new Response(JSON.stringify(all),{headers:{...headers,'Content-Range':'incomplete'}}),
    new Response(JSON.stringify(all),{headers:{'Content-Type':'text/plain'}}),
    new Response(JSON.stringify('x'.repeat(8192)),{headers}),
    new Response(Uint8Array.of(255),{headers}),
  ])await assert.rejects(readServiceDayBody(response,raw=>raw),UnverifiedServiceDay);
});

test('current exact school-local day reads two possible directions in one ordinary GET without roster traffic',async()=>{
  const path='/api/v1/schools/fictional/transport/routes/fictional-route/trips';
  const calls:string[]=[];
  const server=createServer((req,res)=>{
    const url=new URL(req.url??'/','http://127.0.0.1');
    calls.push(req.method+' '+url.pathname);
    assert.equal(url.pathname,path);
    assert.deepEqual(Object.fromEntries(url.searchParams),{from:day,to:day,limit:'3'});
    res.writeHead(200,headers);res.end(JSON.stringify(all));
  });
  server.listen(0,'127.0.0.1'); await once(server,'listening');
  const address=server.address();assert(address&&typeof address!=='string');
  try{
    const url='http://127.0.0.1:'+address.port+path+'?'+new URLSearchParams({from:day,to:day,limit:'3'});
    assert.deepEqual(await readServiceDayBody(await fetch(url,{cache:'no-store'}),raw=>serviceDayRecords(raw as typeof all,day)),
      {pickup,dropOff});
    assert.deepEqual(calls,['GET '+path]);
  }finally{await new Promise<void>(resolve=>server.close(()=>resolve()));}
});

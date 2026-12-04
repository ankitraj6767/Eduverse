import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import {once} from 'node:events';
import {test} from 'node:test';
import {ownActiveConferenceReservation,ownConferenceReservationQuery,readConferenceReservationBody,UnverifiedConferenceReservation}
  from '../lib/member-conference-reservation-read.ts';

const exact='fa3eec55-1f4d-48b6-b6e9-000000000099';
const other='fa3eec55-1f4d-48b6-b6e9-000000000100';
const booking={id:exact,active:true,canCancel:false,label:'Fixture booking'};

test('a canonical booking ID uses its unsigned UUID predecessor and one result',()=>{
  assert.equal(ownConferenceReservationQuery(exact).toString(),'limit=1&after=fa3eec55-1f4d-48b6-b6e9-000000000098');
  assert.equal(ownConferenceReservationQuery('f1000000-0000-0000-8000-000000000000').get('after'),'f1000000-0000-0000-7fff-ffffffffffff');
  assert.equal(ownConferenceReservationQuery('00000000-0000-0000-0000-000000000000').toString(),'limit=1');
  assert.throws(()=>ownConferenceReservationQuery(exact.toUpperCase()),UnverifiedConferenceReservation);
  assert.throws(()=>ownConferenceReservationQuery('not-a-booking-id'),UnverifiedConferenceReservation);
});
test('absence never substitutes a neighboring, inactive, duplicate or unverified booking',()=>{
  assert.equal(ownActiveConferenceReservation(exact,[booking]),booking);
  for(const rows of [[],[{...booking,id:other}],[{...booking,active:false}],[booking,booking]]) {
    assert.equal(ownActiveConferenceReservation(exact,rows),null);
  }
});
const headers={'Content-Type':'application/json','Cache-Control':'no-store'};
test('no partial, malformed, unexpected type or oversized response furnishes details',async()=>{
  for(const res of [
    new Response(JSON.stringify([booking]),{status:206,headers}),
    new Response(JSON.stringify([booking]),{headers:{...headers,'Content-Range':'partial'}}),
    new Response(JSON.stringify([booking]),{headers:{'Content-Type':'text/plain'}}),
    new Response(Uint8Array.of(255),{headers}),
    new Response('['+' '.repeat(8192)+']',{headers}),
    new Response('malformed',{headers}),
  ])await assert.rejects(readConferenceReservationBody(res,raw=>raw),UnverifiedConferenceReservation);
});
test('ordinary readback uses fresh one-row GETs; an absent booking still is not reported cancelled',async()=>{
  const path='/api/v1/schools/fictional/my-conferences/children/linked/reservations';
  const observed:string[]=[];
  let rows=[booking,{...booking,id:other,label:'Other booking'}];
  const server=createServer((req,res)=>{
    const url=new URL(req.url??'/','http://127.0.0.1');
    observed.push(req.method+' '+url.pathname);
    assert.equal(url.searchParams.get('limit'),'1');
    const cursor=url.searchParams.get('after')??'';
    res.writeHead(200,headers);res.end(JSON.stringify(rows.filter(row=>row.id>cursor).slice(0,1)));
  });
  server.listen(0,'127.0.0.1');await once(server,'listening');
  const address=server.address();assert(address&&typeof address!=='string');
  const read=async()=>readConferenceReservationBody(
    await fetch('http://127.0.0.1:'+address.port+path+'?'+ownConferenceReservationQuery(exact),{cache:'no-store'}),
    raw=>ownActiveConferenceReservation(exact,raw as typeof rows));
  try{
    assert.deepEqual(await read(),booking);
    rows=rows.slice(1);
    assert.equal(await read(),null);
    assert.deepEqual(observed,['GET '+path,'GET '+path]);
  }finally{await new Promise<void>(resolve=>server.close(()=>resolve()));}
});

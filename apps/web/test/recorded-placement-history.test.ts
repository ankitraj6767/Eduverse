import assert from 'node:assert/strict';
import {createServer} from 'node:http';
import test from 'node:test';
import {canReadRecordedPlacementHistory,readRecordedPlacementHistory,recordedPlacementHistoryApiPath,
  recordedPlacementHistoryPath,recordedPlacementRosterPath} from '../lib/recorded-placement-history.ts';

const uuid=(n:number)=>'f1111000-0011-4111-8111-'+String(n).padStart(12,'0');
const school=uuid(1),student=uuid(2),from='exact.directory_5';
const row={yearId:uuid(11),yearLabel:'Academic year 2026',startsOn:'2026-04-01',endsOn:'2027-03-31',
  classId:uuid(22),classLabel:'Grade 5',section:'A'};
const earlier={...row,yearId:uuid(12),yearLabel:'Academic year 2025',startsOn:'2025-04-01',endsOn:'2026-03-31',classId:uuid(23)};

test('the staff action uses exactly the existing two native read grants and scoped navigation',()=>{
  assert.equal(canReadRecordedPlacementHistory(['students.read','academics.read']),true);
  for(const grants of [[],['students.read'],['academics.read'],['students.read','academics.manage']])
    assert.equal(canReadRecordedPlacementHistory(grants),false);
  assert.equal(recordedPlacementHistoryPath(school,student,from),'/workspace/'+school+'/students/'+student+'/placements?from='+from);
  assert.equal(recordedPlacementHistoryApiPath(school,student),'/api/v1/schools/'+school+'/students/'+student+'/placements');
  assert.equal(recordedPlacementRosterPath(school,row.yearId,row.classId),'/workspace/'+school+'/academics?year='+row.yearId+'&class='+row.classId);
  assert.throws(()=>recordedPlacementHistoryPath(school,student,'?from=https://test.invalid'));
  assert.throws(()=>recordedPlacementRosterPath(school,row.yearId,'other school'));
});

test('a genuine no-write HTTP fetch renders only the existing bounded placement fields',async()=>{
  const calls:string[]=[];
  const server=createServer((req,res)=>{
    calls.push(req.method+' '+req.url);
    res.writeHead(200,{'Content-Type':'Application/JSON; charset=utf-8'});
    res.end(JSON.stringify([{...row,unrelatedContact:'never projected'},earlier]));
  });
  try{
    await new Promise<void>(resolve=>server.listen(0,'127.0.0.1',resolve));
    const address=server.address();
    assert.ok(address&&typeof address==='object');
    const path=recordedPlacementHistoryApiPath(school,student);
    const wire=await fetch('http://127.0.0.1:'+address.port+path,{cache:'no-store'});
    assert.deepEqual(await readRecordedPlacementHistory(wire),{items:[row,earlier],mayHaveOlderRows:false});
    assert.deepEqual(calls,['GET '+path]);
  }finally{await new Promise<void>((resolve,reject)=>server.close(error=>error?reject(error):resolve()));}
});

test('partial, accepted, non-JSON, corrupt, overlong and inconsistent rows do not prove history or absence',async()=>{
  for(const wire of [
    Response.json([row],{status:206}),Response.json([],{status:202}),
    Response.json([row],{headers:{'Content-Range':''}}),
    Response.json([],{headers:{'Content-Type':'text/plain'}}),
    new Response('{"incomplete":',{headers:{'content-type':'application/json'}}),
    new Response(new Uint8Array([255]),{headers:{'content-type':'application/json'}}),
    new Response(' '.repeat(262_145)+'[]',{headers:{'content-type':'application/json'}}),
    Response.json([earlier,row]),Response.json([row,row]),
    Response.json([row,{...row,yearId:uuid(10)}]),Response.json([{...row,endsOn:'2026-02-31'}]),
    Response.json([{...row,startsOn:'2027-05-01'}]),
  ])assert.equal(await readRecordedPlacementHistory(wire),null);
});

test('only a complete zero-row result is empty; the list limit can never establish exhaustive history',async()=>{
  assert.deepEqual(await readRecordedPlacementHistory(Response.json([])),{items:[],mayHaveOlderRows:false});
  const rows=Array.from({length:101},(_,i)=>({...row,yearId:uuid(100+i)}));
  assert.deepEqual(await readRecordedPlacementHistory(Response.json(rows.slice(0,100))),{
    items:rows.slice(0,100),mayHaveOlderRows:true,
  });
  assert.equal(await readRecordedPlacementHistory(Response.json(rows)),null);
});

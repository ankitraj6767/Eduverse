import assert from 'node:assert/strict';
import test from 'node:test';
import {isLoanDeskFocus,loanDeskPage,loanDeskSearch,readWholeLoanLedger,UnverifiedLoanLedger} from '../lib/library-circulation-desk.ts';

const returnedAt='2026-12-05';
const records=[
  {id:'040',returnedOn:returnedAt},
  {id:'041',returnedOn:null},
  {id:'042',returnedOn:returnedAt},
  {id:'043',returnedOn:null},
];

test('page-local focus uses native return records without reading the lookahead or changing its cursor',()=>{
  const all=loanDeskPage(records,3),open=loanDeskPage(records,3,'open'),returned=loanDeskPage(records,3,'returned');
  assert.deepEqual(all.rows,records.slice(0,3));
  assert.deepEqual(open.rows,[records[1]]);
  assert.deepEqual(returned.rows,[records[0],records[2]]);
  assert.equal(open.more,all.more);
  assert.equal(returned.more,all.more);
  assert.equal(open.more,'042');
  assert.deepEqual(loanDeskPage([records[0],records[1]],1,'open'),{rows:[],more:'040'});
});

test('independent cursor and checked-out/returned navigation stay exact',()=>{
  assert.equal(isLoanDeskFocus('open'),true);assert.equal(isLoanDeskFocus('returned'),true);
  for(const focus of ['all','due',['open','open'],1,null])assert.equal(isLoanDeskFocus(focus),false);
  assert.equal(loanDeskSearch('040','open'),'?after=040&focus=open');
  assert.equal(loanDeskSearch(undefined,'open'),'?focus=open');
  assert.equal(loanDeskSearch('040'),'?after=040');
  assert.equal(loanDeskSearch(),'');
});

test('partial/synthetic failure cannot certify a loan page or a filtered empty page',async()=>{
  const noMedia=new Response('[]',{headers:{'Content-Type':'text/plain'}});
  for(const bad of [Response.json(records,{status:206}),Response.json([],{status:202}),
    Response.json([],{headers:{'Content-Range':''}}),Response.json(records,{headers:{'Content-Range':'items 0-3/12'}}),
    noMedia,new Response('[',{headers:{'Content-Type':'application/json'}})])
    await assert.rejects(readWholeLoanLedger(bad),UnverifiedLoanLedger);
  assert.deepEqual(await readWholeLoanLedger(Response.json(records,{headers:{'Content-Type':'Application/JSON; charset=utf-8'}})),records);
  assert.deepEqual(await readWholeLoanLedger(Response.json([])),[]);
});

import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import test from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import * as react from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {openStockRegister,sealStockRegister} from '../lib/stock-register-ticket.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const folder=resolve(web,'app/workspace/[schoolId]/inventory-stock');
const id=(n:number)=>'8f281ac4-89c7-4daf-9e85-0000000000'+String(n).padStart(2,'0');
const school=id(1),item=id(2),otherSchool=id(3),movement=id(4);
const origin='http://127.0.0.1:8080',token='synthetic-stock-staff',key=new Uint8Array(32).fill(44);
const membership='/api/v1/me/schools',api='/api/v1/schools/'+school+'/inventory/stock';
const exact=api+'/items/'+item,revision=6;
const denied=new Error('Synthetic not found');
type Props=Record<string,unknown>;
function elements(node:unknown):react.ReactElement<Props>[]{
  if(Array.isArray(node))return node.flatMap(elements);
  if(!react.isValidElement<Props>(node))return [];
  return [node,...elements(node.props.children)];
}
function fixture({quantity=4,canRead=true,canManage=true,exactStatus=200}:{
  quantity?:number;canRead?:boolean;canManage?:boolean;exactStatus?:number;
}={}){
  const movementReads:URL[]=[];
  let customRead:Response|undefined;
  let customWrite:Response|undefined;
  let customItemRead:(()=>Response)|undefined;
  const calls:{method:string;path:string;body?:unknown}[]=[],modules=new Map<string,Record<string,unknown>>();
  const values:unknown[]=[],refs:{current:unknown}[]=[];
  let itemRevision=revision,readAllowed=canRead,stateIndex=0,refIndex=0,transition:Promise<void>=Promise.resolve();
  const hooks={...react,useSyncExternalStore:()=>true,useEffect:()=>{},
    useRef:(current:unknown)=>{const i=refIndex++;return refs[i]??={current};},
    useState:(initial:unknown)=>{
      const i=stateIndex++;
      if(!(i in values))values[i]=initial;
      return [values[i],(next:unknown)=>{values[i]=next;}];
    },
    useTransition:()=>[false,(go:()=>Promise<void>)=>{transition=go();}],
  };
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.cache,'no-store');
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    if(url.pathname!==exact+'/movements')assert.equal(url.search,'');
    const body=typeof options?.body==='string'?JSON.parse(options.body) as Record<string,unknown>:undefined;
    const path=url.pathname,method=options?.method??'';
    calls.push({method,path,body});
    if(method==='GET'){
      if(path===membership)return Response.json([{id:school,slug:'synthetic-school',displayName:'Synthetic stock school',
        permissions:[...(readAllowed?['inventory.stock.read']:[]),...(canManage?['inventory.stock.manage']:[])]}]);
      if(path===api+'/capabilities')return Response.json({canRead:readAllowed,canManage});
      if(path===exact+'/movements'){
        movementReads.push(url);
        if(customRead)return customRead;
        return Response.json([{id:movement,itemRevision:revision+1,direction:'USED',amount:4,
          previousQuantity:4,resultingQuantity:0,movedOn:'2026-11-27',movedAt:'2026-11-26T20:20:00Z',
          actorSubject:'hidden stock actor'}],{headers:{'Cache-Control':'no-store'}});
      }
      assert.equal(path,exact);
      assert.ok(readAllowed,'a manager-only actor never reads a balance');
      if(customItemRead)return customItemRead();
      return exactStatus===200?Response.json({id:item,code:'PAPER',label:'Synthetic paper',unitLabel:'boxes',
        quantity,active:true,revision:itemRevision}):new Response(null,{status:exactStatus});
    }
    assert.equal(method,'POST');
    assert.equal(path,exact+'/movements');
    if(body?.expectedRevision!==itemRevision)return new Response(null,{status:409});
    const delta=body.direction==='USED'?-Number(body.amount):Number(body.amount),after=quantity+delta;
    if(after<0||after>1_000_000_000)return new Response(null,{status:409});
    return customWrite ?? Response.json({id:movement,itemRevision:itemRevision+1},{status:201});
  };
  function load(file:string):Record<string,unknown>{
    const prior=modules.get(file);if(prior)return prior;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const mod={exports:{}};modules.set(file,mod.exports);
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})((name:string)=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='react')return hooks;
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {key:()=>key,sessionToken:async()=>token,appOrigin:()=>origin};
      if(name.endsWith('/print-controls'))return {RevalidatePrivatePage:()=>null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    },mod,mod.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return mod.exports;
  }
  const actions=load(resolve(folder,'actions.ts')) as typeof import('../app/workspace/[schoolId]/inventory-stock/actions.ts');
  async function open(){
    const page=load(resolve(folder,'page.tsx')) as typeof import('../app/workspace/[schoolId]/inventory-stock/page.tsx');
    const client=load(resolve(folder,'write-form.tsx'));
    const selection=await sealStockRegister(key,token,school,{kind:'item',item});
    const tree=await page.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve({selection})});
    const form=elements(tree).find(node=>node.type===client.StockWriteForm);
    assert.ok(form);
    return form.props;
  }
  async function receiptPage(url:string) {
    const page=load(resolve(folder,'page.tsx')) as typeof import('../app/workspace/[schoolId]/inventory-stock/page.tsx');
    const selection=new URL(url,origin).searchParams.get('selection');
    assert.ok(selection);
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve({selection})}));
  }
  function render(props:Props){
    stateIndex=0;refIndex=0;
    const Component=load(resolve(folder,'write-form.tsx')).StockWriteForm as (args:Props)=>react.ReactNode;
    const tree=Component(props);
    return {tree,html:renderToStaticMarkup(tree)};
  }
  async function interact({tree}:{tree:react.ReactNode}){
    const submit=elements(tree).find(node=>node.type==='form')?.props.onSubmit;
    assert.equal(typeof submit,'function');
    (submit as (event:{preventDefault:()=>void})=>void)({preventDefault(){}});
    await transition;
  }
  return {calls,actions,open,render,interact,receiptPage,movementReads,customMovement:(value:Response)=>{customRead=value;},posts:()=>calls.filter(({method})=>method==='POST'),
    movementWriteReply:(value:Response)=>{customWrite=value;},
    editRevision:(value:number)=>{itemRevision=value;},
    exactItemReply:(reply?:()=>Response)=>{customItemRead=reply;},
    revokeRead:()=>{readAllowed=false;},draft:(direction:'USED'|'RECEIPT',amount:number)=>{
      values[0]='movement';values[1]=direction;values[4]=String(amount);
    },confirm:()=>{values[11]=true;}};
}
const reads=[membership,api+'/capabilities',exact].map(path=>({method:'GET',path,body:undefined}));
// A normal page proves complete membership on both sides of the live capability,
// before and after the private body and once more before rendering.
const readProof=[membership,api+'/capabilities',membership];
const pageReads=(body:string)=>[membership,api+'/capabilities',...readProof,body,...readProof,...readProof]
  .map(path=>({method:'GET',path,body:undefined}));

test('exact stock movement unable to fit the current balance stays in the editable draft and cannot be confirmed',async()=>{
  const f=fixture(),props=await f.open();
  f.draft('USED',5);
  await f.interact(f.render(props));
  const html=f.render(props).html;
  assert.match(html,/The reviewed use exceeds stock at this item revision/);
  assert.match(html,/name="stock-amount"|id="stock-amount"/);
  assert.doesNotMatch(html,/Confirm change|Confirm this exact change/);
  assert.deepEqual(f.calls,[...pageReads(exact),...reads]);
});

test('an exact authorized balance review shows before and conditional after, then dispatches the unchanged sealed movement',async()=>{
  const f=fixture(),props=await f.open();
  f.draft('USED',4);
  await f.interact(f.render(props));
  let view=f.render(props);
  assert.match(view.html,/<dt>Balance at reviewed revision<\/dt><dd>4 boxes<\/dd>/);
  assert.match(view.html,/<dt>Balance if this movement is recorded<\/dt><dd>0 boxes<\/dd>/);
  assert.doesNotMatch(view.html,/Stock movement recorded/);
  assert.deepEqual(f.calls,[...pageReads(exact),...reads]);
  f.confirm();
  await f.interact(f.render(props));
  view=f.render(props);
  assert.match(view.html,/Stock movement recorded/);
  assert.match(view.html,/<dt>Confirmed revision<\/dt><dd>7<\/dd>/);
  const posts=f.posts();
  assert.equal(posts.length,1);
  const [sent]=posts;
  assert.ok(sent);
  const body=sent.body;
  assert.ok(body && typeof body==='object' && 'operationId' in body);
  const operationId=body.operationId;
  assert.ok(typeof operationId==='string');
  assert.match(operationId,/^[0-9a-f-]{36}$/);
  assert.deepEqual(sent,{method:'POST',path:exact+'/movements',body:{operationId,
    expectedRevision:revision,direction:'USED',amount:4}});
});

test('native upper balance bound keeps an impossible receipt editable and accepts the exact endpoint',async()=>{
  const f=fixture({quantity:999_999_999}),props=await f.open();
  f.draft('RECEIPT',2);
  await f.interact(f.render(props));
  const invalid=f.render(props).html;
  assert.match(invalid,/The reviewed receipt exceeds the stock limit/);
  assert.doesNotMatch(invalid,/Confirm change|Balance if this movement is recorded/);
  f.draft('RECEIPT',1);
  await f.interact(f.render(props));
  const valid=f.render(props).html;
  assert.match(valid,/<dt>Balance if this movement is recorded<\/dt><dd>1000000000 boxes<\/dd>/);
  assert.deepEqual(f.calls,[...pageReads(exact),...reads,...reads]);
});

test('the new projection does not widen manage-only, denied, mismatched, or stale exact scope',async()=>{
  const draft={kind:'movement',item,expectedRevision:revision,direction:'USED',amount:1};
  const exactSelection=await sealStockRegister(key,token,school,{kind:'exact',item,expectedRevision:revision});
  const manager=fixture({canRead:false});
  const known=await manager.actions.prepareStockChange({school,draft});
  assert.equal(known.kind,'ready');
  assert.equal('movementBalance' in known,false);
  if(known.kind==='ready'){
    assert.equal((await manager.actions.confirmStockChange({school,selection:known.selection,confirmed:true})).kind,'success');
    assert.equal('movementBalance' in (await openStockRegister(key,known.selection,token,school))!,false);
  }
  assert.equal((await manager.actions.prepareStockChange({school,draft,exact:exactSelection})).kind,'denied');
  assert.ok(manager.calls.every(({path})=>path!==exact));
  const reader=fixture({canManage:false});
  assert.equal((await reader.actions.prepareStockChange({school,draft,exact:exactSelection})).kind,'denied');
  assert.deepEqual(reader.calls,reads.slice(0,2));
  const mismatch=fixture();
  const foreign=await sealStockRegister(key,token,otherSchool,{kind:'exact',item,expectedRevision:revision});
  assert.equal((await mismatch.actions.prepareStockChange({school,draft,exact:foreign})).kind,'denied');
  assert.deepEqual(mismatch.calls,reads.slice(0,2));
  const exactDenied=fixture({exactStatus:403});
  assert.equal((await exactDenied.actions.prepareStockChange({school,draft,exact:exactSelection})).kind,'denied');
  assert.deepEqual(exactDenied.calls,reads);
  const stale=fixture();
  stale.editRevision(revision+1);
  assert.equal((await stale.actions.prepareStockChange({school,draft,exact:exactSelection})).kind,'denied');
  assert.deepEqual(stale.calls,reads);
});

test('a mounted item loses the balance preview when its active read capability is revoked',async()=>{
  const f=fixture(),props=await f.open();
  f.revokeRead();
  f.draft('USED',2);
  await f.interact(f.render(props));
  const html=f.render(props).html;
  assert.doesNotMatch(html,/Confirm change|Balance at reviewed revision|Balance if this movement is recorded/);
  assert.deepEqual(f.calls,[...pageReads(exact),...reads.slice(0,2)]);
  assert.equal(f.posts().length,0);
});

test('a valid projection stays conditional; a later changed revision is not claimed committed or retried',async()=>{
  const f=fixture(),props=await f.open();
  f.draft('USED',2);
  await f.interact(f.render(props));
  assert.match(f.render(props).html,/Balance if this movement is recorded<\/dt><dd>2 boxes/);
  f.editRevision(revision+1);
  f.confirm();
  await f.interact(f.render(props));
  const html=f.render(props).html;
  assert.match(html,/rejected this exact revision or change/);
  assert.doesNotMatch(html,/Stock movement recorded|Confirmed revision|Retry same movement|Check recorded movement/);
  assert.equal(f.calls.filter(({method})=>method==='POST').length,1);
});

async function confirmedReceipt(f:ReturnType<typeof fixture>){
  const prepared=await f.actions.prepareStockChange({school,draft:{kind:'movement',item,expectedRevision:revision,direction:'USED',amount:4}});
  assert.equal(prepared.kind,'ready');
  if(prepared.kind!=='ready')throw new Error('No reviewed movement');
  const outcome=await f.actions.confirmStockChange({school,selection:prepared.selection,confirmed:true});
  assert.equal(outcome.kind,'success');
  if(outcome.kind!=='success')throw new Error('No movement receipt');
  return outcome;
}

test('one exact confirmed receipt opens historical balance with no new write, raw identifier or actor',async()=>{
  const f=fixture(), receipt=await confirmedReceipt(f);
  assert.ok(receipt.movementUrl);
  const html=await f.receiptPage(receipt.movementUrl);
  assert.match(html,/Exact recorded stock movement/);
  assert.match(html,/Balance at this movement[^<]*<\/dt><dd>4 → 0/);
  assert.doesNotMatch(html,new RegExp(movement+'|'+item+'|hidden stock actor'));
  assert.equal(f.posts().length,1);
  assert.equal(f.movementReads.length,1);
  assert.deepEqual([...f.movementReads[0].searchParams],[['limit','1'],['after',String(revision)]]);
});

test('partial response or reviewed fields mismatch are unavailable; newer or different record is not asserted to be this receipt',async()=>{
  const f=fixture(), receipt=await confirmedReceipt(f);
  assert.ok(receipt.movementUrl);
  const row={id:movement,itemRevision:revision+1,direction:'USED',amount:4,previousQuantity:4,resultingQuantity:0,
    movedOn:'2026-11-27',movedAt:'2026-11-26T20:20:00Z'};
  for(const response of [
    Response.json([row],{status:206,headers:{'Cache-Control':'no-store'}}),
    Response.json([row],{headers:{'Cache-Control':'no-store','Content-Range':'items 0-0/2'}}),
    Response.json([row]),
    Response.json([{...row,amount:3,resultingQuantity:1}],{headers:{'Cache-Control':'no-store'}}),
    Response.json([row,row],{headers:{'Cache-Control':'no-store'}}),
    new Response(null,{status:503}),
  ]){
    f.customMovement(response);
    const html=await f.receiptPage(receipt.movementUrl);
    assert.match(html,/could not be checked/);
    assert.match(html,/Recheck this exact movement/);
    assert.doesNotMatch(html,/Balance at this movement/);
  }
  f.customMovement(Response.json([{...row,itemRevision:revision+2}],{headers:{'Cache-Control':'no-store'}}));
  assert.match(await f.receiptPage(receipt.movementUrl),/was not found in this exact read/);
  assert.equal(f.posts().length,1);
});
test('management-only gets no read link and restored strict receipt access does not survive a revoke',async()=>{
  const manager=fixture({canRead:false}), hidden=await confirmedReceipt(manager);
  assert.equal(hidden.movementUrl,undefined);
  assert.equal(manager.movementReads.length,0);
  const both=fixture(), shown=await confirmedReceipt(both);
  assert.ok(shown.movementUrl);
  both.revokeRead();
  await assert.rejects(both.receiptPage(shown.movementUrl),denied);
  assert.equal(both.movementReads.length,0);
});

test('a read-only later history row opens a fresh exact movement and returns to the same cursor',async()=>{
  const f=fixture({canManage:false});
  const url=async (choice:Parameters<typeof sealStockRegister>[3],owner=token,tenant=school)=>
    '/workspace/'+school+'/inventory-stock?'+new URLSearchParams({selection:await sealStockRegister(key,owner,tenant,choice)});
  const history=await url({kind:'ledger',item,after:5});
  const selection=(path:string)=>new URL(path,origin).searchParams.get('selection')!;
  const href=(html:string,label:string)=>{
    const value=html.match(new RegExp('href="([^"]+)"(?: [^>]+)?>'+label+'<[/]a>'))?.[1];
    assert.ok(value,'missing exact '+label+' link');
    return value;
  };
  const row={id:movement,itemRevision:7,direction:'USED',amount:4,
    previousQuantity:4,resultingQuantity:0,movedOn:'2026-11-27',movedAt:'2026-11-26T20:20:00Z'};
  const reply=(rows:typeof row[],status=200,ranged=false)=>Response.json(rows,{status,headers:{
    'Cache-Control':'no-store',...(ranged?{'Content-Range':'items 0-0/2'}:{}),
  }});

  for(const status of [206,200]){
    f.customMovement(reply([row],status,true));
    const markup=await f.receiptPage(history);
    assert.match(markup,/This movement history page could not be verified/);
    assert.doesNotMatch(markup,/Check recorded movement|Revision 7|Balance: 4/);
    assert.equal(selection(href(markup,'Check this history page again')),selection(history));
  }
  f.customMovement(reply([row]));
  const initial=await f.receiptPage(history);
  assert.match(initial,/Balance: 4 → 0 · Revision 7/);
  const target=href(initial,'Check recorded movement');
  assert.ok(!target.includes(item)&&!target.includes(movement));
  const selected=await openStockRegister(key,selection(target),token,school);
  assert.deepEqual(selected,{kind:'history-movement',item,movement,itemRevision:7,
    direction:'USED',amount:4,historyAfter:5});
  assert.deepEqual(f.movementReads.map((read)=>Object.fromEntries(read.searchParams)),
    Array.from({length:3},()=>({limit:'25',after:'5'})));

  for(const status of [206,200]){
    f.customMovement(reply([row],status,true));
    const invalid=await f.receiptPage(target);
    assert.match(invalid,/The exact recorded movement could not be checked/);
    assert.doesNotMatch(invalid,/Recorded revision|Balance at this movement|No change was resent/);
    assert.equal(selection(href(invalid,'Recheck this exact movement')),selection(target));
  }
  f.customMovement(reply([{...row,id:id(9),itemRevision:8}]));
  const missing=await f.receiptPage(target);
  assert.match(missing,/The selected movement was not found in this exact read/);
  assert.doesNotMatch(missing,/Recorded revision|Balance at this movement/);

  const before=f.calls.length;
  f.customMovement(reply([row]));
  const verified=await f.receiptPage(target);
  assert.match(verified,/<dt>Balance at this movement<[/]dt><dd>4 → 0<[/]dd>/);
  assert.match(verified,/These are the balances at this recorded movement, not current stock/);
  assert.doesNotMatch(verified,/Confirm change|Stock movement recorded|Open current item|hidden stock actor/);
  assert.deepEqual(f.calls.slice(before),pageReads(exact+'/movements'));
  assert.deepEqual(Object.fromEntries(f.movementReads.at(-1)!.searchParams),{limit:'1',after:'6'});
  const back=href(verified,'Back to movement history');
  assert.deepEqual(await openStockRegister(key,selection(back),token,school),{kind:'ledger',item,after:5});
  f.customMovement(reply([row]));
  assert.match(await f.receiptPage(back),/Balance: 4 → 0 · Revision 7/);
  assert.deepEqual(Object.fromEntries(f.movementReads.at(-1)!.searchParams),{limit:'25',after:'5'});

  assert.ok(selected?.kind==='history-movement');
  const [protectedHeader, encryptedKey, iv, ciphertext, tag]=selection(target).split('.');
  const tampered=[protectedHeader,encryptedKey,iv,(ciphertext[0]==='A'?'B':'A')+ciphertext.slice(1),tag].join('.');
  const count=f.movementReads.length;
  await assert.rejects(f.receiptPage(await url(selected,'other-session')),denied);
  await assert.rejects(f.receiptPage(await url(selected,token,otherSchool)),denied);
  await assert.rejects(f.receiptPage('/workspace/'+school+'/inventory-stock?selection='+tampered),denied);
  await assert.rejects(()=>url({...selected,historyAfter:7}));
  f.revokeRead();
  await assert.rejects(f.receiptPage(target),denied);
  assert.equal(f.movementReads.length,count);
  assert.deepEqual(f.posts(),[]);
});

test('history waits for the same exact stock item after a preflight outage without reading a ledger or replaying a write',async()=>{
  const f=fixture({canManage:false});
  const chosen=await sealStockRegister(key,token,school,{kind:'ledger',item,after:5});
  const history='/workspace/'+school+'/inventory-stock?'+new URLSearchParams({selection:chosen});
  for(const reject of [
    ()=>new Response(null,{status:503}),
    ()=>new Response(null,{status:429}),
    ()=>{throw new DOMException('Read aborted','AbortError');},
    ()=>{throw new DOMException('Deadline','TimeoutError');},
    ()=>{throw new TypeError('fetch failed',{cause:new Error('Synthetic connection loss')});},
  ]){
    f.exactItemReply(reject);
    const before=f.calls.length,markup=await f.receiptPage(history);
    assert.match(markup,/This movement history page could not be verified/);
    assert.doesNotMatch(markup,/Synthetic paper|Balance:|Check recorded movement|No movements are available|Back to item details/);
    const retry=markup.match(/href="([^"]+)">Check this history page again<[/]a>/)?.[1];
    assert.equal(retry,history);
    assert.deepEqual(await openStockRegister(key,new URL(retry!,origin).searchParams.get('selection')!,token,school),
      {kind:'ledger',item,after:5});
    assert.deepEqual(f.calls.slice(before),pageReads(exact));
  }
  assert.equal(f.movementReads.length,0);
  assert.equal(f.posts().length,0);
  f.exactItemReply();
  assert.match(await f.receiptPage(history),/Balance: 4 → 0 · Revision 7/);
  assert.deepEqual(f.movementReads.map((read)=>Object.fromEntries(read.searchParams)),[{limit:'25',after:'5'}]);
  assert.equal(f.posts().length,0);
});

test('history item preflight never disguises denial, wrong identity or implementation errors as an outage',async()=>{
  const f=fixture({canManage:false});
  const chosen=await sealStockRegister(key,token,school,{kind:'ledger',item,after:5});
  const history='/workspace/'+school+'/inventory-stock?'+new URLSearchParams({selection:chosen});
  for(const status of [401,403,404]){
    f.exactItemReply(()=>new Response(null,{status}));
    await assert.rejects(f.receiptPage(history),denied);
  }
  f.exactItemReply(()=>Response.json({id:id(21),code:'PAPER',label:'Wrong stock item',unitLabel:'boxes',
    quantity:4,active:true,revision}));
  await assert.rejects(f.receiptPage(history),/Unexpected private stock item/);
  for(const failure of [
    new TypeError('fetch failed'),
    new TypeError('implementation error',{cause:new Error('fixture')}),
  ]){
    f.exactItemReply(()=>{throw failure;});
    await assert.rejects(f.receiptPage(history),(actual)=>actual===failure);
  }
  assert.equal(f.movementReads.length,0);
  assert.equal(f.posts().length,0);
});

test('a movement confirmation cannot succeed on a valid body in an incomplete or wrong-media receipt',async()=>{
  const receipt={id:movement,itemRevision:revision+1};
  for(const reply of [
    Response.json(receipt,{status:202}),
    Response.json(receipt,{status:206}),
    Response.json(receipt,{status:201,headers:{'Content-Range':'items 0-0/2'}}),
    new Response(JSON.stringify(receipt),{status:201,headers:{'Content-Type':'text/plain'}}),
    new Response(new TextEncoder().encode(JSON.stringify(receipt)),{status:200}),
    Response.json(receipt,{status:201,headers:{'Content-Type':'application/json, text/plain'}}),
  ]){
    const f=fixture();
    f.movementWriteReply(reply);
    const prepared=await f.actions.prepareStockChange({school,draft:{kind:'movement',item,expectedRevision:revision,direction:'USED',amount:4}});
    assert.equal(prepared.kind,'ready');
    if(prepared.kind!=='ready')throw new Error('No reviewed movement');
    const outcome=await f.actions.confirmStockChange({school,selection:prepared.selection,confirmed:true});
    assert.equal(outcome.kind,'uncertain');
    assert.match(outcome.message,/Check the recorded movement without submitting it again/);
    assert.doesNotMatch(outcome.message,/Retry this same review/);
    assert.equal(f.posts().length,1);
    assert.equal(f.movementReads.length,0);
  }
  for(const status of [200,201]){
    const f=fixture();
    f.movementWriteReply(Response.json(receipt,{status,headers:{'Content-Type':'application/json; charset=UTF-8'}}));
    await confirmedReceipt(f);
    assert.equal(f.posts().length,1);
  }
});

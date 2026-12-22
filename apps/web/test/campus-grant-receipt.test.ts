import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {test} from 'node:test';
import {compileFunction} from 'node:vm';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as campusContracts from '../lib/campus-directory-contracts.ts';

const token='synthetic-campus-manager',manage='campus_access.grants.manage';
const id=(n:number)=>'c07f6910-0c06-44e1-a973-'+String(n).padStart(12,'0');
const school=id(800),otherSchool=id(801),campus=id(802),grant=id(803),otherGrant=id(804);
const app='/workspace/'+school+'/campus-grant-receipt';
const native='/api/v1/schools/'+school+'/campuses/'+campus+'/access-grants/'+grant;
const noStore={'Cache-Control':'no-store'};
const denied=new Error('Synthetic workspace denial');
const receipt={id:grant,revoked:false};
const member=(permissions:string[]=[manage])=>({id:school,displayName:'Fictional school',permissions});
const external=createRequire(import.meta.url);
class ApiError extends Error {
  readonly status:number;
  constructor(status:number){super('Synthetic private API error');this.status=status;}
}

function load<T>(path:string,deps:Record<string,unknown>):T {
  const file=new URL(path,import.meta.url);
  const js=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,
    compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022,jsx:ts.JsxEmit.ReactJSX}}).outputText;
  const exports={};
  compileFunction(js,['require','exports'])((name:string)=>Object.hasOwn(deps,name)?deps[name]:external(name),exports);
  return exports as T;
}
function setup({reply=()=>Response.json(receipt,{headers:noStore}),permissions=[manage],
  current=()=>[member()]}:{
  reply?:()=>Response;permissions?:string[];current?:()=>ReturnType<typeof member>[];
}={}){
  const calls:string[]=[];
  const api={
    ApiError,
    async response(path:string,accessToken:string,...rest:unknown[]){
      assert.equal(accessToken,token);assert.deepEqual(rest,[]);
      calls.push(path);return reply();
    },
    async memberships(accessToken:string,options:unknown){
      assert.equal(accessToken,token);assert.deepEqual(options,{requireCompleteResponse:true});
      calls.push('current-memberships');return current();
    },
  };
  const helper=load<typeof import('../lib/campus-grant-receipt-api.ts')>('../lib/campus-grant-receipt-api.ts',{
    'server-only':{},'./api':api,'./campus-directory-contracts':campusContracts,
  });
  const page=load<typeof import('../app/workspace/[schoolId]/campus-grant-receipt/page')>(
    '../app/workspace/[schoolId]/campus-grant-receipt/page.tsx',{
      'next/navigation':{notFound(){throw denied;}},
      '../../../../lib/api':api,'../../../../lib/campus-grant-receipt-api':helper,
      '../../../../lib/academic-view':{
        academicView:(task:Promise<unknown>)=>task,
        async signedSchool(raw:string){
          if(raw!==school)throw denied;
          return {school:member(permissions),token};
        },
      },
      '../homework/frame':{HomeworkFrame:({children}:{children:unknown})=>children},
      '../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
    }).default;
  return {calls,helper,show:async(query:Record<string,string|string[]|undefined>={},schoolId=school)=>
    renderToStaticMarkup(await page({params:Promise.resolve({schoolId}),searchParams:Promise.resolve(query)}))};
}

test('manager can inspect one known exact campus/grant without directory authority or eager read',async()=>{
  let revoked=false;
  const f=setup({reply:()=>Response.json({id:grant,revoked},{headers:noStore})});
  const home=await f.show();
  assert.ok(home.includes('action="'+app+'"'));
  assert.match(home,/Known grant reference/);
  assert.doesNotMatch(home,/Recorded campus grant receipt|Not revoked/);
  assert.deepEqual(f.calls,[]);
  const preselected=await f.show({campus});
  assert.ok(preselected.includes('value="'+campus+'"'));
  assert.doesNotMatch(preselected,/Recorded campus grant receipt/);
  assert.deepEqual(f.calls,[]);
  const checked=await f.show({campus:'  '+campus.toUpperCase()+'  ',grant:grant.toUpperCase()});
  assert.match(checked,/Recorded campus grant receipt/);
  assert.match(checked,/Not revoked/);
  assert.match(checked,/does not establish current effective campus access or identify the recipient/);
  assert.doesNotMatch(checked,/subject|membershipGeneration|Assigned campus|Revoke grant|Issue grant/);
  assert.deepEqual(f.calls,[native,'current-memberships']);
  revoked=true;
  const after=await f.show({campus,grant});
  assert.match(after,/>Revoked</);assert.doesNotMatch(after,/Not revoked/);
  assert.deepEqual(f.calls,[native,'current-memberships',native,'current-memberships']);
});

test('wrong school or non-manager roles never probe a private receipt; ambiguous or invalid selections never read',async()=>{
  for(const permissions of [[],['campuses.directory.read'],['campuses.directory.manage'],['campus_access.assigned.read'],['schools.roles.manage']]){
    const f=setup({permissions});
    await assert.rejects(f.show({campus,grant}),denied);
    assert.deepEqual(f.calls,[]);
  }
  const f=setup();
  await assert.rejects(f.show({campus,grant},otherSchool),denied);
  for(const query of [{campus:[campus,campus],grant},{campus,grant:[grant,grant]},{campus,grant,subject:'synthetic'}])
    await assert.rejects(f.show(query),denied);
  for(const query of [{campus:'bad',grant},{grant},{campus,grant:'00000000-0000-0000-0000-000000000000'},
    {campus:'00000000-0000-0000-0000-000000000000',grant}]){
    assert.match(await f.show(query),/No grant was checked/);
  }
  assert.deepEqual(f.calls,[]);
  assert.throws(()=>f.helper.campusGrantReceiptPath(school,undefined,grant));
});

test('native denials and loss of exact manager membership discard the previous receipt without fallback',async()=>{
  let status=200,available=true;
  const f=setup({reply:()=>{
    if(status!==200)throw new ApiError(status);
    return Response.json(receipt,{headers:noStore});
  },current:()=>available?[member()]:[member([])]});
  assert.match(await f.show({campus,grant}),/Recorded campus grant receipt/);
  for(const next of [403,404]){
    status=next;
    const deniedHtml=await f.show({campus,grant});
    assert.match(deniedHtml,/This campus grant receipt is not available/);
    assert.doesNotMatch(deniedHtml,/Recorded campus grant receipt|Not revoked/);
  }
  status=200;available=false;
  assert.match(await f.show({campus,grant}),/This campus grant receipt is not available/);
  for(const current of [()=>[],()=>[member(),member()]]){
    const f=setup({current});
    const unavailable=await f.show({campus,grant});
    assert.match(unavailable,/This campus grant receipt is not available/);
    assert.doesNotMatch(unavailable,/Recorded campus grant receipt|Not revoked/);
    assert.deepEqual(f.calls,[native,'current-memberships']);
  }
  const expired=setup({reply:()=>{throw new ApiError(401);}});
  await assert.rejects(expired.show({campus,grant}),ApiError);
  assert.deepEqual(expired.calls,[native]);
  assert.deepEqual(f.calls,[native,'current-memberships',native,native,native,'current-memberships']);
});

test('exact private response grammar accepts reordered fields and native no-store header directives',async()=>{
  const good=setup({reply:()=>new Response('{\r\n "revoked": true, "id" : "'+grant+'" }',{
    headers:{'Cache-Control':'no-cache, no-store, max-age=0, must-revalidate','Content-Type':'application/json; charset=UTF-8','Age':'0'},
  })});
  assert.match(await good.show({campus,grant}),/>Revoked</);
  assert.deepEqual(good.calls,[native,'current-memberships']);
});

test('wrong, cacheable, ambiguous, extra, partial, non-UTF8 or overlarge receipt never renders details or retries automatically',async()=>{
  const raw=(body:string,headers:Record<string,string>={})=>new Response(body,{
    headers:{...noStore,'Content-Type':'application/json',...headers},
  });
  for(const reply of [
    ()=>Response.json({...receipt,id:otherGrant},{headers:noStore}),
    ()=>Response.json({...receipt,subject:'private-target'},{headers:noStore}),
    ()=>Response.json({...receipt,revoked:'false'},{headers:noStore}),
    ()=>Response.json(receipt),
    ()=>Response.json(receipt,{headers:{'Cache-Control':'public, no-store'}}),
    ()=>Response.json(receipt,{headers:{'Cache-Control':'no-store,no-store'}}),
    ()=>Response.json(receipt,{headers:{'Cache-Control':'no-store, max-age="0"'}}),
    ()=>Response.json(receipt,{headers:{...noStore,'Age':'3'}}),
    ()=>Response.json(receipt,{status:206,headers:noStore}),
    ()=>Response.json(receipt,{headers:{...noStore,'Content-Range':'bytes 0-10/100'}}),
    ()=>raw(JSON.stringify(receipt),{'Content-Type':'application/json; charset=iso-8859-1'}),
    ()=>new Response(JSON.stringify(receipt),{headers:noStore}),
    ()=>raw('{"id":"'+grant+'","id":"'+grant+'","revoked":false}'),
    ()=>raw('{"id":"'+grant+'","\\u0072evoked":false}'),
    ()=>raw('{"id":"'+grant+'","revoked":true,"revoked":false}'),
    ()=>raw(JSON.stringify(receipt)+' '+JSON.stringify(receipt)),
    ()=>raw(JSON.stringify(receipt)+' '.repeat(513)),
    ()=>raw(JSON.stringify(receipt),{'Content-Length':'1'}),
    ()=>raw(JSON.stringify(receipt),{'Content-Length':'999'}),
    ()=>new Response(new Uint8Array([0xc3,0x28]),{headers:{...noStore,'Content-Type':'application/json'}}),
    ()=>{throw new ApiError(503);},
    ()=>{throw new DOMException('Synthetic timeout','TimeoutError');},
    ()=>{throw new TypeError('Synthetic transport failure');},
  ]){
    const f=setup({reply});
    const html=await f.show({campus,grant});
    assert.match(html,/The recorded campus grant could not be verified/);
    assert.doesNotMatch(html,/Recorded campus grant receipt|Not revoked|private-target|>Revoked</);
    assert.ok(html.includes('href="'+app+'?campus='+campus+'&amp;grant='+grant+'">Check this receipt again</a>'));
    assert.deepEqual(f.calls,[native]);
  }
});

test('an oversized streamed receipt cancels the exact response without trying another request',async()=>{
  const encoder=new TextEncoder();
  let pulls=0,cancels=0;
  const chunks=[encoder.encode(JSON.stringify(receipt)),new Uint8Array(512).fill(0x20)];
  const body=new ReadableStream<Uint8Array>({
    pull(controller){const chunk=chunks[pulls++];if(chunk)controller.enqueue(chunk);else controller.close();},
    cancel(){cancels++;},
  },{highWaterMark:0});
  const f=setup({reply:()=>new Response(body,{headers:{...noStore,'Content-Type':'application/json'}})});
  assert.match(await f.show({campus,grant}),/No grant details are shown/);
  assert.deepEqual(f.calls,[native]);assert.equal(pulls,2);assert.equal(cancels,1);assert.equal(body.locked,false);
});

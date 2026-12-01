import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {beforeHelpdeskNote,helpdeskNoteUrl} from '../lib/member-helpdesk-note-contracts.ts';
import {openHelpdesk} from '../lib/member-helpdesk-ticket.ts';
import {openHelpdeskNote,sealHelpdeskNote} from '../lib/member-helpdesk-note-ticket.ts';

const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'2ac47c68-c5fe-48f4-82c5-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'},ticketId=id(4);
const createdAt='2026-11-28T09:00:00Z';
const ticket={id:ticketId,categoryId:id(3),categoryLabel:'Synthetic support',title:'Synthetic ticket',body:'Synthetic follow-up',
  state:'OPEN',resolution:null,createdAt,closedAt:null,revision:0};
const row=(sequence:number)=>({sequence,id:id(sequence+100),createdAt,authorKind:sequence%2?'MEMBER':'SUPPORT',
  body:'Synthetic note '+sequence,authorSubject:'Private metadata not projected'});
const origin='http://127.0.0.1:8080',token='synthetic-member',denied=new Error('Synthetic unavailable');
const key=new Uint8Array(32).fill(77);
const membership='/api/v1/me/schools',base='/api/v1/schools/'+school.id+'/my-helpdesk';
const exact=base+'/tickets/'+ticketId,notesApi=exact+'/messages';

function fixture({rows=[],enabled=true,notesStatus=200,ticketStatus=200}:{
  rows?:ReturnType<typeof row>[];enabled?:boolean;notesStatus?:number|DOMException;ticketStatus?:number;
}={}){
  const calls:{path:string;query:Record<string,string>}[]=[];
  const cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    assert.equal(new Headers(options?.headers).get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    calls.push({path,query:Object.fromEntries(url.searchParams)});
    if(path===membership)return Response.json([{...school,permissions:[]}]);
    if(path===base+'/capabilities')return Response.json({enabled});
    if(path===exact)return ticketStatus===200?Response.json(ticket):new Response(null,{status:ticketStatus});
    assert.equal(path,notesApi);
    if(notesStatus instanceof DOMException)throw notesStatus;
    return notesStatus===200?Response.json(rows):new Response(null,{status:notesStatus});
  };
  function load(file:string):Record<string,unknown>{
    const cached=cache.get(file);
    if(cached)return cached;
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,
        ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const module={exports:{}};
    cache.set(file,module.exports);
    const importPath=(name:string):unknown=>{
      if(name==='server-only')return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:()=>{throw denied;}};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name.endsWith('.module.css'))return {helpdesk:'helpdesk',plain:'plain'};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {key:()=>key,sessionToken:async()=>token};
      const workspace='app/workspace/[schoolId]';
      if(path===resolve(web,workspace,'my-report-cards/print-controls'))return {RevalidatePrivatePage:()=>null};
      if(path===resolve(web,workspace,'my-helpdesk/forms'))return {};
      if(path===resolve(web,workspace,'my-helpdesk/notes/note-form'))return {HelpdeskNoteForm:()=>createElement('p',null,'Existing note form')};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}});
    return module.exports;
  }
  const entry=load(resolve(web,'app/workspace/[schoolId]/my-helpdesk/notes/page.tsx')) as {
    default:(request:{params:Promise<{schoolId:string}>;searchParams:Promise<{selection:string}>})=>Promise<ReactNode>;
  };
  const renderSelection=async(selection:string)=>renderToStaticMarkup(await entry.default({
    params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve({selection}),
  }));
  const renderTicket=async(selection:string)=>{
    const {default: Detail}=load(resolve(web,'app/workspace/[schoolId]/my-helpdesk/page.tsx')) as
      typeof import('../app/workspace/[schoolId]/my-helpdesk/page.tsx');
    return renderToStaticMarkup(await Detail({params:Promise.resolve({schoolId:school.id}),searchParams:Promise.resolve({selection})}));
  };
  return {calls,paths:()=>calls.map(({path})=>path),renderSelection,renderTicket,async render(after?:number,ownerToken=token){
    return renderSelection(await sealHelpdeskNote(key,ownerToken,school.id,{kind:'history',ticket:ticketId,after}));
  }};
}
const ordinary=[membership,base+'/capabilities',exact,notesApi];

test('member history refuses an omitted numbered position on the opening page, within a page, or just after a receipt cursor',async()=>{
  for(const [rows,after] of [[[row(2)],0],[[row(1),row(3)],0],[[row(26)],24],[[row(25),row(27)],24]] as const){
    const f=fixture({rows:[...rows]});
    await assert.rejects(f.render(after),/Unexpected private follow-up page/);
    assert.deepEqual(f.paths(),ordinary);
    assert.deepEqual(f.calls.at(-1),{path:notesApi,query:{after:String(after),limit:'25'}});
  }
});

test('contiguous member and support notes preserve the existing receipt anchor and hide actor identity',async()=>{
  const sequence=25,cursor=beforeHelpdeskNote(sequence),f=fixture({rows:[row(25),row(26)]});
  const html=await f.render(cursor);
  assert.match(html,/<ol class="academic-list" start="25">/);
  assert.match(html,/id="note-25".*?>You<\/h3>/);
  assert.match(html,/id="note-26".*?>School support<\/h3>/);
  assert.doesNotMatch(html,/Private metadata/);
  assert.match(html,/Existing note form/);
  const tokenized=await sealHelpdeskNote(key,token,school.id,{kind:'history',ticket:ticketId,after:cursor});
  assert.match(helpdeskNoteUrl(school.id,tokenized,sequence),/#note-25$/);
  assert.deepEqual(f.paths(),ordinary);
});

test('lookahead keeps the exact page cursor and empty first/continuation pages retain the established messages',async()=>{
  const f=fixture({rows:Array.from({length:25},(_,i)=>row(i+1))}),html=await f.render();
  assert.match(html,/id="note-24"/);
  assert.doesNotMatch(html,/id="note-25"/);
  const next=html.match(/href="([^"]+)">Next page<\/a>/)?.[1];
  assert.ok(next);
  const selection=new URL(next,origin).searchParams.get('selection');
  assert.ok(selection);
  assert.deepEqual(await openHelpdeskNote(key,selection,token,school.id),{kind:'history',ticket:ticketId,after:24});
  const invalid=fixture({rows:[...Array.from({length:24},(_,i)=>row(i+1)),row(26)]});
  await assert.rejects(invalid.render(),/Unexpected private follow-up page/);
  assert.match(await fixture().render(),/There are no follow-up notes yet/);
  assert.match(await fixture().render(24),/No more follow-up notes on this page/);
});

test('session-bound selection, module setting, and exact message authorization are unchanged',async()=>{
  const other=fixture();
  await assert.rejects(other.render(undefined,'other synthetic viewer'),denied);
  assert.deepEqual(other.paths(),ordinary.slice(0,2));
  const off=fixture({enabled:false});
  await assert.rejects(off.render(),denied);
  assert.deepEqual(off.paths(),ordinary.slice(0,2));
  const forbidden=fixture({notesStatus:403});
  await assert.rejects(forbidden.render(),denied);
  assert.deepEqual(forbidden.paths(),ordinary);
});

test('temporary missing history offers exactly one manual retry for the same verified ticket and sequence',async()=>{
  const cursor=24;
  const selection=await sealHelpdeskNote(key,token,school.id,{kind:'history',ticket:ticketId,after:cursor});
  const expected=helpdeskNoteUrl(school.id,selection);
  for(const status of [502,503,504,new DOMException('Synthetic deadline','TimeoutError')]){
    const f=fixture({notesStatus:status});
    const html=await f.renderSelection(selection);
    assert.match(html,/Follow-up history could not be checked right now/);
    assert.doesNotMatch(html,/Synthetic ticket|Synthetic follow-up|Synthetic note|Existing note form|is closed|no follow-up|No more follow-up|First page|Next page/);
    const hrefs=[...html.matchAll(/href="([^"]+)"[^>]*>Retry this follow-up page<[/]a>/g)];
    assert.equal(hrefs.length,1);
    assert.equal(hrefs[0]?.[1],expected);
    assert.deepEqual(f.paths(),ordinary);
    assert.deepEqual(f.calls.at(-1),{path:notesApi,query:{after:String(cursor),limit:'25'}});
    const back=new URL(hrefs[0]![1]!,origin).searchParams.get('selection')!;
    assert.deepEqual(await openHelpdeskNote(key,back,token,school.id),{kind:'history',ticket:ticketId,after:cursor});

    const restored=fixture({rows:[row(25)]});
    assert.match(await restored.renderSelection(back),/Synthetic note 25/);
    assert.deepEqual(restored.paths(),ordinary);
    assert.deepEqual(restored.calls.at(-1),{path:notesApi,query:{after:String(cursor),limit:'25'}});
  }
  for(const status of [401,403,404]){
    const f=fixture({notesStatus:status});
    await assert.rejects(f.renderSelection(selection),denied);
    assert.deepEqual(f.paths(),ordinary);
  }
  const ownTicketDenied=fixture({ticketStatus:403,notesStatus:503});
  await assert.rejects(ownTicketDenied.renderSelection(selection),denied);
  assert.deepEqual(ownTicketDenied.paths(),ordinary.slice(0,3));
  const abort=new DOMException('Synthetic abort','AbortError');
  await assert.rejects(fixture({notesStatus:abort}).renderSelection(selection),abort);
});


test('an unavailable note page can return to its verified owned ticket status without reading notes again',async()=>{
  const f=fixture({notesStatus:503});
  const html=await f.render(24);
  assert.match(html,/Follow-up history unavailable/);
  assert.doesNotMatch(html,/Synthetic ticket|Synthetic follow-up|Existing note form|Review cancellation/);
  const link=html.match(/href="([^"]+)">Back to ticket details<[/]a>/)?.[1];
  assert.ok(link,'the independently readable ticket remains reachable during a note outage');
  assert.ok(!link.includes(ticketId));
  const address=new URL(link,origin);
  assert.equal(address.pathname,'/workspace/'+school.id+'/my-helpdesk');
  assert.deepEqual([...address.searchParams.keys()],['selection']);
  const detail=address.searchParams.get('selection')!;
  assert.deepEqual(await openHelpdesk(key,detail,token,school.id),{kind:'detail',ticket:ticketId});
  assert.deepEqual(f.paths(),ordinary);
  const returned=await f.renderTicket(detail);
  assert.match(returned,/<h2 id="helpdesk-exact">Ticket details/);
  assert.match(returned,/Synthetic ticket/);
  assert.deepEqual(f.paths().slice(4),ordinary.slice(0,3));

  const revoked=fixture({ticketStatus:404,notesStatus:503});
  await assert.rejects(revoked.renderTicket(detail),denied);
  assert.deepEqual(revoked.paths(),ordinary.slice(0,3));
});

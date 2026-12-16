import assert from 'node:assert/strict';
import {existsSync,readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {test} from 'node:test';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,isValidElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';

type Query=Record<string,string|string[]|undefined>;
const web=fileURLToPath(new URL('../',import.meta.url)),external=createRequire(import.meta.url);
const id=(n:number)=>'c71a5ad2-b2cc-4883-abe1-'+String(n).padStart(12,'0');
const school={id:id(1),slug:'synthetic-school',displayName:'Synthetic school'};
const child={studentId:id(11),displayName:'Synthetic student'},origin='http://127.0.0.1:8080';
const token='synthetic-report-member',denied=new Error('Synthetic unavailable');
const app='/workspace/'+school.id+'/my-report-cards',member='/api/v1/me/schools',schoolApi='/api/v1/schools/'+school.id;
const reportsApi=schoolApi+'/my-report-cards',linkedApi=schoolApi+'/my-children',ownApi=schoolApi+'/my-student';
const report=(cursor:number,templateLabel:string,termLabel='First term',version=1)=>({
  cursor:id(cursor),yearId:id(cursor+200),termId:id(cursor+300),templateLabel,termLabel,version,
});
const subject=report(21,'Progress report'),alternative=report(22,'Performance summary');
const canary='Private record pointer';
const pdfBodyCanary='Private student name from the report detail';
const detailFor=(row=subject,version=row.version)=>({
  version,studentName:pdfBodyCanary,classLabel:'Grade 5',section:'A',termLabel:row.termLabel,templateLabel:row.templateLabel,
  sections:[{kind:'TEACHER_REMARKS',heading:'Teacher remarks'}],exams:[],attendance:[],teacherRemarks:'Synthetic private remark',
});
const detailApi=schoolApi+'/academic-years/'+subject.yearId+'/terms/'+subject.termId+'/my-report-card';
const ownDetailApi=detailApi+'/exact',childDetailApi=detailApi+'/children/'+child.studentId+'/exact';
const childPdfApi=detailApi+'/children/'+child.studentId+'/pdf',ownPdfApi=detailApi+'/pdf';
const fixturePdf='%PDF-1.4\n1 0 obj\n<< >>\nendobj\n%%EOF\n';


function reportHistory() {
  type Listener=(event:Pick<PageTransitionEvent,'persisted'>)=>void;
  const listeners=new Map<string,Listener>(), effects:(()=>void|(()=>void))[]=[];
  const styles=new Map<string,{value:string;priority:string}>();
  const view={hidden:false,inert:false,style:{setProperty:(name:string,value:string,priority:string)=>styles.set(name,{value,priority})}};
  const checking={hidden:true};
  let reloads=0;
  const assertConcealed=()=>{
    assert.equal(view.hidden,true);
    assert.equal(view.inert,true);
    assert.deepEqual(styles.get('display'),{value:'none',priority:'important'});
    assert.equal(checking.hidden,false);
  };
  return {view,checking,listeners,styles,effects,assertConcealed,reloads:()=>reloads,
    event:(name:string,persisted:boolean)=>listeners.get(name)?.({persisted}),
    document:{getElementById:(id:string)=>id==='content'?view:id==='checking-current-report-access'?checking:null},
    window:{
      addEventListener:(name:string,listener:Listener)=>{assert.equal(listeners.has(name),false);listeners.set(name,listener);},
      removeEventListener:(name:string,listener:Listener)=>{if(listeners.get(name)===listener)listeners.delete(name);},
      location:{reload:()=>{assertConcealed();reloads++;}},
    },
  };
}

function fixture({rows=[subject,alternative],linked=true,linkedChildren=[child],linkedReply,detail=detailFor(),membership=true,availability=false,rawList,refreshedList,pdfReply,verifiedOwn=true,ownReply,history}:{
  history?:ReturnType<typeof reportHistory>;pdfReply?:Response;verifiedOwn?:boolean;ownReply?:number|Error;linkedReply?:number|Error|Response;rows?:ReturnType<typeof report>[];linked?:boolean;linkedChildren?:typeof child[];detail?:ReturnType<typeof detailFor>|number|Response|Error;membership?:boolean;availability?:boolean;rawList?:number|string|Error|Response;refreshedList?:ReturnType<typeof report>[]|number|string|Response;
}={}){
  const calls:{path:string;query:Record<string,string>}[]=[];
  const exactSelections:Record<string,string|null>[]=[];
  const pdfSelections:Record<string,string|null>[]=[];
  let reportLists=0;
  const cache=new Map<string,Record<string,unknown>>();
  const fetchFixture:typeof fetch=async(url,options)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,origin);
    assert.equal(options?.method,'GET');
    assert.equal(options?.cache,'no-store');
    assert.equal(options?.body,undefined);
    const headers=new Headers(options?.headers);
    assert.equal(headers.get('Authorization'),'Bearer '+token);
    const path=url.pathname;
    const cursor=headers.get('X-Eduverse-Report-Cursor'),version=headers.get('X-Eduverse-Report-Version');
    if(path===ownDetailApi||path===childDetailApi){
      assert.equal(url.search,'');
      assert.equal(options?.redirect,'error');
      assert.equal(headers.get('Accept'),'application/json');
      assert.ok(options?.signal instanceof AbortSignal);
      exactSelections.push({cursor,version});
    } else if(path===childPdfApi||path===ownPdfApi){
      assert.equal(options?.redirect,'error');
      assert.equal(headers.get('Accept'),'application/pdf');
      assert.ok(options?.signal instanceof AbortSignal);
      pdfSelections.push({cursor,version});
    } else {
      assert.equal(cursor,null);
      assert.equal(version,null);
    }
    calls.push({path,query:Object.fromEntries(url.searchParams)});
    if(path===member)return Response.json(membership?[{...school,permissions:[]}]:[]);
    if(path===linkedApi){
      if(linkedReply instanceof Error)throw linkedReply;
      if(linkedReply instanceof Response)return linkedReply;
      if(linkedReply!==undefined)return new Response('Private linked-child upstream reason',{status:linkedReply});
      return Response.json(linked?linkedChildren:[]);
    }
    if(path===ownApi){
      if(ownReply instanceof Error)throw ownReply;
      if(ownReply!==undefined)return new Response('Private own-student upstream reason',{status:ownReply});
      return verifiedOwn?Response.json({displayName:child.displayName}):new Response(null,{status:404});
    }
    if(path===childPdfApi||path===ownPdfApi){
      assert.deepEqual([...url.searchParams],[['version','1']]);
      return pdfReply??new Response(fixturePdf,{headers:{'Content-Type':'application/pdf',
        ...(path===childPdfApi?{'X-Eduverse-Report-Selection':'exact-v1','Cache-Control':'no-store'}:{})}});
    }
    if(path===ownDetailApi||path===childDetailApi){
      if(detail instanceof Error)throw detail;
      if(detail instanceof Response)return detail;
      return typeof detail==='number'?new Response('Internal body',{status:detail}):Response.json(detail,{headers:{'Cache-Control':'no-store'}});
    }
    assert.ok(path===reportsApi||linkedChildren.some(row=>path===reportsApi+'/children/'+row.studentId),path);
    reportLists++;
    const list=reportLists>1&&refreshedList!==undefined?refreshedList:rawList??rows;
    if(list instanceof Error)throw list;
    if(list instanceof Response)return list;
    if(typeof list==='number')return new Response('Synthetic private refusal',{status:list});
    return typeof list==='string'?new Response(list):Response.json(list.map((row)=>({...row,privateIdentity:canary})),
      {headers:{'Cache-Control':'no-store'}});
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
      if(name.endsWith('.module.css'))return {};
      if(name==='react'&&history&&file.endsWith('/my-report-cards/print-controls.tsx'))
        return {...external(name),useLayoutEffect:(effect:()=>void|(()=>void))=>history.effects.push(effect)};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>token,key:()=>new Uint8Array(32),appOrigin:()=>origin};
      if(path===resolve(web,'lib/family-report-availability-session'))
        return {reportAvailabilitySession:async()=>availability?{token,binding:'a'.repeat(64)}:null};
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process','window','document'],{filename:file})(
      importPath,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:origin}},history?.window,history?.document);
    return module.exports;
  }
  const entry=load(resolve(web,'app/workspace/[schoolId]/my-report-cards/page.tsx')) as {
    default:(request:{params:Promise<{schoolId:string}>;searchParams:Promise<Query>})=>Promise<ReactNode>;
  };
  const tree=(query:Query={mode:'student'})=>entry.default({params:Promise.resolve({schoolId:school.id}),
    searchParams:Promise.resolve(query)});
  return {calls,exactSelections,pdfSelections,paths:()=>calls.map(({path})=>path),tree,async render(query?:Query){
    return renderToStaticMarkup(await tree(query));
  },async download(query:Record<string,string>){
    const pdf=load(resolve(web,'app/workspace/[schoolId]/my-report-cards/pdf/route.ts')) as {
      GET:(request:{nextUrl:URL;headers:Headers;signal:AbortSignal},context:{params:Promise<{schoolId:string}>})=>Promise<Response>;
    };
    return pdf.GET({nextUrl:new URL(app+'/pdf?'+new URLSearchParams(query),origin),
      headers:new Headers({'Sec-Fetch-Site':'same-origin'}),signal:new AbortController().signal},
      {params:Promise.resolve({schoolId:school.id})});
  }};
}
test('a selected family report conceals its rendered content before retained history and rechecks the same document once',async()=>{
  const query={mode:'children',child:child.studentId,report:subject.cursor,version:'1'};
  for(const observedSave of [true,false]){
    const history=reportHistory();
    const f=fixture({history});
    const html=await f.render(query);
    assert.match(html,/<p id="checking-current-report-access"[^>]*role="status" hidden="">Checking current report access…<\/p>\s*<main id="content"/);
    const report=html.slice(html.indexOf('<main id="content"'),html.indexOf('</main>'));
    assert.ok(report.includes(pdfBodyCanary));
    assert.ok(report.includes('Synthetic private remark'));
    assert.equal(history.effects.length,1);
    const unmount=history.effects[0]!();
    assert.deepEqual([...history.listeners.keys()],['pagehide','pageshow']);

    history.event('pagehide',false);
    history.event('pageshow',false);
    assert.equal(history.view.hidden,false);
    assert.equal(history.view.inert,false);
    assert.equal(history.checking.hidden,true);
    assert.equal(history.styles.size,0);
    assert.equal(history.reloads(),0);

    const originalReads=f.paths();
    if(observedSave){
      history.event('pagehide',true);
      history.assertConcealed();
      assert.equal(history.reloads(),0);
    }
    history.event('pageshow',true);
    history.event('pageshow',true);
    assert.equal(history.reloads(),1);
    history.assertConcealed();
    assert.deepEqual(f.paths(),originalReads,'the guard does not make a background report request');
    assert.equal(typeof unmount,'function');
    unmount?.();
    assert.equal(history.listeners.size,0);
  }

  const deniedHistory=reportHistory();
  const unlinked=fixture({linked:false,history:deniedHistory});
  await assert.rejects(unlinked.render(query),(error:unknown)=>error===denied);
  assert.deepEqual(unlinked.paths(),[member,linkedApi]);
  assert.equal(deniedHistory.effects.length,0);
});

function reportLinks(html:string){
  return Array.from(html.matchAll(/<a class="button secondary" aria-label="([^"]+)" href="([^"]+)">(Open report card)<\/a>/g),
    ([,label,href,visible])=>{const url=new URL(href.replaceAll('&amp;','&'),origin);
      return {label,visible,path:url.pathname,query:Object.fromEntries(url.searchParams)};
    });
}

test('same-term released reports have distinct names that start with the visible link text and retain the exact report URL',async()=>{
  const f=fixture(),html=await f.render(),links=reportLinks(html);
  assert.deepEqual(links,[
    {label:'Open report card for First term, Progress report, version 1',visible:'Open report card',path:app,
      query:{mode:'student',report:subject.cursor,version:'1'}},
    {label:'Open report card for First term, Performance summary, version 1',visible:'Open report card',path:app,
      query:{mode:'student',report:alternative.cursor,version:'1'}},
  ]);
  assert.ok(links.every(({label,visible})=>label.startsWith(visible)));
  assert.doesNotMatch(html,new RegExp(canary));
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:ownApi,query:{}},{path:reportsApi,query:{limit:'21'}}]);
});

test('identical spoken captions are numbered within the visible page without exposing year IDs or changing the linked-child URL',async()=>{
  const rows=[subject,report(22,'PROGRESS  REPORT','FIRST TERM'),report(23,'Other report')];
  const f=fixture({rows}),childAfter=id(10),after=id(20);
  const links=reportLinks(await f.render({mode:'children',child:child.studentId,childAfter,after}));
  assert.deepEqual(links.map(({label})=>label),[
    'Open report card for First term, Progress report, version 1, report 1 on this page',
    'Open report card for FIRST TERM, PROGRESS  REPORT, version 1, report 2 on this page',
    'Open report card for First term, Other report, version 1',
  ]);
  assert.ok(links.every(({label})=>rows.every(({yearId,termId})=>!label.includes(yearId)&&!label.includes(termId))));
  assert.deepEqual(links[1].query,{mode:'children',child:child.studentId,childAfter,after,report:rows[1].cursor,version:'1'});
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:linkedApi,query:{limit:'25',after:childAfter}},
    {path:reportsApi+'/children/'+child.studentId,query:{limit:'21',after}}]);
});

test('lookahead does not participate in visible naming or change the next page pointer',async()=>{
  const rows=Array.from({length:21},(_,i)=>report(i+21,i===20?'Template 1':'Template '+(i+1)));
  const f=fixture({rows}),html=await f.render();
  assert.equal(reportLinks(html).length,20);
  assert.match(reportLinks(html)[0].label,/Template 1, version 1$/);
  assert.match(html,new RegExp('after='+rows[19].cursor+'">Next page'));
  assert.doesNotMatch(html,new RegExp(rows[20].cursor));
});

test('co-named linked children have distinct visible and accessible report choices on the exact chooser page',async()=>{
  const named=[{studentId:id(11),displayName:'Alex Éxample'},{studentId:id(12),displayName:'Alex Éxample'},
    {studentId:id(13),displayName:' ALEX  E\u0301XAMPLE '},{studentId:id(14),displayName:' '}
  ];
  const additional=Array.from({length:21},(_,index)=>({studentId:id(index+15),
    displayName:index===20?'Synthetic linked 0':'Synthetic linked '+index,
  }));
  const f=fixture({linkedChildren:[...named,...additional],availability:true}),childAfter=id(10);
  const html=await f.render({mode:'children',childAfter});
  const links=Array.from(html.matchAll(/<a class="button secondary"\s+aria-label="([^"]+)" href="([^"]+)">(View reports)<[/]a>/g),
    ([,label,href,visible])=>{const url=new URL(href!.replaceAll('&amp;','&'),origin);
      return {label,visible,path:url.pathname,query:Object.fromEntries(url.searchParams)};
    });
  assert.deepEqual(links.slice(0,5).map(({label})=>label),[
    'View reports for Alex Éxample, linked student 1 on this page',
    'View reports for Alex Éxample, linked student 2 on this page',
    'View reports for ALEX ÉXAMPLE, linked student 3 on this page',
    'View reports for linked student 4 on this page',
    'View reports for Synthetic linked 0',
  ]);
  assert.equal(links.length,24);
  assert.ok(links.every(({label,visible,path,query})=>label!.startsWith(visible!) && !label!.includes(query.child!)&&path===app));
  assert.deepEqual(links.slice(0,5).map(({query})=>query),[...named,additional[0]!].map(({studentId})=>({
    mode:'children',child:studentId,childAfter,
  })));
  for(let i=1;i<=4;i++)assert.match(html,new RegExp('<p class="hint">Linked student '+i+' on this page<[/]p>'));
  assert.doesNotMatch(html,/Linked student 5 on this page|Download PDF|Open report card|Check report availability/);
  assert.ok(html.includes('childAfter='+additional[19]!.studentId+'">Next page'));
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:linkedApi,query:{limit:'25',after:childAfter}}]);
  const second=await f.render(links[1]!.query);
  assert.match(second,/Linked child: <strong>Alex Éxample/);
  assert.deepEqual(f.calls.slice(2),[{path:member,query:{}},{path:linkedApi,query:{limit:'25',after:childAfter}},
    {path:reportsApi+'/children/'+named[1]!.studentId,query:{limit:'21'}}]);
});

test('an unlinked child still cannot read names, reports or their released metadata',async()=>{
  const f=fixture({linked:false});
  await assert.rejects(f.render({mode:'children',child:child.studentId}),denied);
  assert.deepEqual(f.paths(),[member,linkedApi]);
});

const childCursor=id(10),reportCursor=id(20);
const childLink={mode:'children',child:child.studentId,childAfter:childCursor,after:reportCursor,report:subject.cursor,version:'1'};
const listQuery={mode:'children',child:child.studentId,childAfter:childCursor,after:reportCursor};
test('a temporary exact guardian bookmark outage retains the complete selection without report authority',async()=>{
  const pending=fixture({linkedReply:503,availability:true});
  const html=await pending.render(childLink);
  assert.match(html,/Could not verify linked students/);
  assert.doesNotMatch(html,/Synthetic student|Private linked-child upstream reason|Open report card|Download PDF|Check report availability/);
  const retry=html.match(/href="([^"]+)">Retry this selection<\/a>/)?.[1];
  assert.ok(retry);
  const same=new URL(retry.replaceAll('&amp;','&'),origin);
  assert.equal(same.pathname,app);
  assert.deepEqual(Object.fromEntries(same.searchParams),childLink);
  assert.deepEqual(pending.calls,[{path:member,query:{}},{path:linkedApi,query:{limit:'25',after:childCursor}}]);
  assert.deepEqual(pending.exactSelections,[]);
  const restored=fixture();
  assert.match(await restored.render(Object.fromEntries(same.searchParams)),/Private student name from the report detail/);
  assert.deepEqual(restored.paths(),[member,linkedApi,reportsApi+'/children/'+child.studentId,childDetailApi]);
  const revoked=fixture({linkedChildren:[{studentId:id(12),displayName:'Unrelated sibling'}]});
  await assert.rejects(revoked.render(childLink),denied);
  assert.deepEqual(revoked.paths(),[member,linkedApi]);
});
test('an exact selected-child list keeps both cursors on a manual retry without opening a report',async()=>{
  const pending=fixture({linkedReply:503,availability:true});
  const html=await pending.render(listQuery);
  assert.match(html,/Could not verify linked students/);
  assert.doesNotMatch(html,/Synthetic student|Private linked-child upstream reason|Open report card|Download PDF|Check report availability/);
  const retry=html.match(/href="([^"]+)">Retry this selection<\/a>/)?.[1];
  assert.ok(retry);
  const target=new URL(retry.replaceAll('&amp;','&'),origin);
  assert.equal(target.pathname,app);
  assert.deepEqual(Object.fromEntries(target.searchParams),listQuery);
  const checks=[{path:member,query:{}},{path:linkedApi,query:{limit:'25',after:childCursor}}];
  assert.deepEqual(pending.calls,checks);
  assert.deepEqual(pending.exactSelections,[]);
  assert.deepEqual(pending.pdfSelections,[]);

  const ready=fixture();
  const restored=await ready.render(Object.fromEntries(target.searchParams));
  assert.match(restored,/Linked child: <strong>Synthetic student/);
  assert.match(restored,/Open report card/);
  assert.doesNotMatch(restored,/Could not verify linked students|Download PDF/);
  assert.deepEqual(ready.calls,[...checks,{path:reportsApi+'/children/'+child.studentId,query:{limit:'21',after:reportCursor}}]);
  assert.deepEqual(ready.exactSelections,[]);
  assert.deepEqual(ready.pdfSelections,[]);

  for(const linkedReply of [401,403,404]){
    const deniedRetry=fixture({linkedReply});
    await assert.rejects(deniedRetry.render(listQuery),denied);
    assert.deepEqual(deniedRetry.calls,checks);
  }
  const sibling=fixture({linkedChildren:[{studentId:id(12),displayName:'Unrelated sibling'}]});
  await assert.rejects(sibling.render(listQuery),denied);
  assert.deepEqual(sibling.calls,checks);
});

test('an incomplete linked-child page cannot authorize the chooser, exact report view or PDF',async()=>{
  const expectedProof=[{path:member,query:{}},{path:linkedApi,query:{limit:'25',after:childCursor}}];
  const displayName='Incomplete upstream child canary';
  const rows=[{...child,displayName}];
  for(const status of [206,200]){
    const headers=new Headers({'Cache-Control':'no-store'});
    if(status===200)headers.set('Content-Range','bytes 0-15/256');
    const reply=()=>Response.json(rows,{status,headers});
    const chooser=fixture({linkedReply:reply()});
    const html=await chooser.render({mode:'children',childAfter:childCursor});
    assert.match(html,/Could not verify linked students/);
    assert.doesNotMatch(html,/Incomplete upstream child canary|No linked children are available|Open report card|Download PDF/);
    assert.ok(html.includes('childAfter='+childCursor+'">Retry this linked student page</a>'));
    assert.deepEqual(chooser.calls,expectedProof);

    for(const query of [childLink,listQuery]){
      const exact=fixture({linkedReply:reply(),availability:true});
      const neutral=await exact.render(query);
      assert.match(neutral,/Could not verify linked students/);
      assert.match(neutral,/No linked student or report was opened/);
      assert.doesNotMatch(neutral,/Incomplete upstream child canary|No linked children are available|Private student name|Open report card|Download PDF|Print report card|Check report availability/);
      const retry=neutral.match(/href="([^"]+)">Retry this selection<[/]a>/)?.[1];
      assert.ok(retry);
      const target=new URL(retry.replaceAll('&amp;','&'),origin);
      assert.equal(target.pathname,app);
      assert.deepEqual(Object.fromEntries(target.searchParams),query);
      assert.deepEqual(exact.calls,expectedProof);
      assert.deepEqual(exact.exactSelections,[]);
      assert.deepEqual(exact.pdfSelections,[]);
    }

    const download=fixture({linkedReply:reply()});
    const result=await download.download(childLink);
    assert.equal(result.status,503);
    assert.equal(result.headers.get('Cache-Control'),'private, no-store');
    assert.equal(result.headers.get('Content-Disposition'),null);
    assert.doesNotMatch(await result.text(),/Incomplete upstream child canary|%PDF-/);
    assert.deepEqual(download.calls,expectedProof);
    assert.deepEqual(download.pdfSelections,[]);
  }

  const valid=fixture({linkedReply:Response.json(rows,{headers:{'Cache-Control':'no-store'}})});
  assert.match(await valid.render(childLink),/Private student name from the report detail/);
  assert.deepEqual(valid.exactSelections,[{cursor:subject.cursor,version:'1'}]);
  const validPdf=fixture({linkedReply:Response.json(rows,{headers:{'Cache-Control':'no-store'}})});
  const pdf=await validPdf.download(childLink);
  assert.equal(pdf.status,200);
  assert.match(await pdf.text(),/^%PDF-/);
  assert.deepEqual(validPdf.pdfSelections,[{cursor:subject.cursor,version:'1'}]);
});

function expectRecovery(html:string,target:Query=listQuery){
  assert.match(html,/A newer report version is available/);
  assert.match(html,/role="status">This link does not open the current released version/);
  assert.doesNotMatch(html,/Released report card"|Download PDF|Print report card|Private student name|Synthetic private remark|Open report card|Check report availability/);
  const anchor=html.match(/href="([^"]+)">Back to released reports<\/a>/)?.[1];
  assert.ok(anchor);
  const resolved=new URL(anchor.replaceAll('&amp;','&'),origin);
  assert.equal(resolved.pathname,app);
  assert.deepEqual(Object.fromEntries(resolved.searchParams),target);
}
test('an authorized old release link recovers exact child and page without fetching or rendering a different release',async()=>{
  const current={...subject,version:2};
  const f=fixture({rows:[current]});
  expectRecovery(await f.render(childLink));
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:linkedApi,query:{limit:'25',after:childCursor}},
    {path:reportsApi+'/children/'+child.studentId,query:{limit:'21',after:reportCursor}}]);
});

const ownListQuery={mode:'student',after:reportCursor};
const ownLink={...ownListQuery,report:subject.cursor,version:'1'};
const ownRead=[member,ownApi,reportsApi,ownDetailApi];
test('own detail sends only the exact selected summary headers to the private exact route',async()=>{
  const actual=25;
  const chosen={...subject,version:actual};
  const f=fixture({rows:[chosen],detail:detailFor(chosen)});
  const html=await f.render({...ownLink,version:String(actual)});
  assert.deepEqual(f.paths(),ownRead);
  assert.deepEqual(f.exactSelections,[{cursor:chosen.cursor,version:String(actual)}]);
  assert.deepEqual(f.calls.at(-2)?.query,{limit:'21',after:reportCursor});
  assert.match(html,/Private student name from the report detail/);
  assert.match(html,/Download PDF/);
  assert.doesNotMatch(html,/Internal body|A newer report version/);
});
test('own exact 404 rechecks only the same page and gives neutral recovery only for the same newer released pointer',async()=>{
  const newer={...subject,version:2,templateLabel:'Changed private report template'};
  const f=fixture({rows:[subject],detail:404,refreshedList:[newer],availability:true});
  const html=await f.render(ownLink);
  expectRecovery(html,ownListQuery);
  assert.doesNotMatch(html,/Changed private report template|Internal body/);
  assert.deepEqual(f.paths(),[...ownRead,reportsApi]);
  assert.deepEqual(f.calls.at(-1)?.query,f.calls.at(-3)?.query);
  assert.deepEqual(f.exactSelections,[{cursor:subject.cursor,version:'1'}]);
});
test('own unlinked, withdrawn, ambiguous, and mismatched results cannot open or resolve to another release',async()=>{
  const unlinked=fixture({verifiedOwn:false});
  await assert.rejects(unlinked.render(ownLink),denied);
  assert.deepEqual(unlinked.paths(),[member,ownApi]);
  for(const refreshedList of [[],[subject],[{...subject,cursor:alternative.cursor,version:2}],
    [{...subject,version:2,termId:alternative.termId}], '[','403',403] as const){
    const f=fixture({rows:[subject],detail:404,refreshedList:typeof refreshedList==='object'?[...refreshedList]:refreshedList});
    await assert.rejects(f.render(ownLink),denied);
    assert.deepEqual(f.paths(),[...ownRead,reportsApi]);
    assert.equal(f.exactSelections.length,1);
  }
  for(const detail of [401,403,429,detailFor(subject,2),{...detailFor(subject),termLabel:'Unrelated term'}]){
    const f=fixture({rows:[subject],detail,refreshedList:[{...subject,version:2}]});
    await assert.rejects(f.render(ownLink));
    assert.deepEqual(f.paths(),ownRead);
  }
  const stale=fixture({rows:[{...subject,version:2}]});
  expectRecovery(await stale.render(ownLink),ownListQuery);
  assert.deepEqual(stale.paths(),ownRead.slice(0,-1));
});
test('an exact guardian 404 rechecks the exact child page before offering manual list recovery',async()=>{
  const next={...subject,version:2};
  const f=fixture({rows:[subject],detail:404,refreshedList:[next]});
  expectRecovery(await f.render(childLink));
  assert.deepEqual(f.paths(),[member,linkedApi,reportsApi+'/children/'+child.studentId,
    childDetailApi,reportsApi+'/children/'+child.studentId]);
  assert.deepEqual(f.calls.at(-1)?.query,{limit:'21',after:reportCursor});
});
test('revoked links, wrong or off-page cursor, future versions, and unrelated or denied details do not recover',async()=>{
  const noMembership=fixture({membership:false,rows:[{...subject,version:2}]});
  await assert.rejects(noMembership.render(childLink),denied);
  assert.deepEqual(noMembership.paths(),[member]);
  const unlinked=fixture({linked:false,rows:[{...subject,version:2}]});
  await assert.rejects(unlinked.render(childLink),denied);
  assert.deepEqual(unlinked.paths(),[member,linkedApi]);
  for(const [query,rows] of [
    [{...childLink,report:id(49)},[subject]],
    [{...childLink,version:'3'},[{...subject,version:2}]],
    [{...childLink,report:id(70)},Array.from({length:21},(_,i)=>report(i+50,'Synthetic lookahead'))],
  ] as const){
    const f=fixture({rows:[...rows]});
    await assert.rejects(f.render(query),denied);
    assert.ok(!f.paths().includes(childDetailApi));
  }
  for(const detail of [401,403,429,
    {...detailFor(subject),termLabel:'Different term'},new TypeError('Unexpected implementation failure')]){
    const f=fixture({rows:[subject],detail});
    await assert.rejects(f.render(childLink));
    assert.equal(f.paths().length,4);
  }
  const behind=fixture({rows:[{...subject,version:2}],detail:detailFor()});
  await assert.rejects(behind.render({...childLink,version:'2'}),denied);
});
test('a detail GET never opens partial, pending, unreadable or temporarily unavailable report content',async()=>{
  for(const detail of [Response.json(detailFor(),{status:206,headers:{'Cache-Control':'no-store'}}),
    Response.json(detailFor(),{status:202,headers:{'Cache-Control':'no-store'}}),
    new Response('{"secret":"Private malformed report bytes"',{headers:{'Content-Type':'application/json','Cache-Control':'no-store'}}),{...detailFor(),version:0},503,
    new DOMException('Private upstream reason','TimeoutError')]){
    const f=fixture({rows:[subject],detail,availability:true});
    const html=await f.render(childLink);
    assert.match(html,/Could not verify this released report/);
    assert.match(html,/role="alert">No report or download was opened/);
    assert.doesNotMatch(html,/Private malformed report bytes|Private upstream reason|Internal body|Private student name|Synthetic student|Synthetic private remark|Open report card|Download PDF|Print report card|Check report availability|A newer report version/);
    for(const [label,query] of [['Retry this report',childLink],['Back to released reports',listQuery]] as const){
      const href=html.match(new RegExp('href="([^"]+)">'+label+'</a>'))?.[1];
      assert.ok(href,label);
      const target=new URL(href.replaceAll('&amp;','&'),origin);
      assert.equal(target.pathname,app);
      assert.deepEqual(Object.fromEntries(target.searchParams),query);
    }
    assert.deepEqual(f.paths(),[member,linkedApi,reportsApi+'/children/'+child.studentId,childDetailApi]);
  }
});

test('manual retry rechecks the exact current school, child and released record before opening',async()=>{
  const outage=fixture({rows:[subject],detail:503});
  const html=await outage.render(childLink);
  const href=html.match(/href="([^"]+)">Retry this report<\/a>/)?.[1];
  assert.ok(href);
  const retryQuery=Object.fromEntries(new URL(href.replaceAll('&amp;','&'),origin).searchParams);
  assert.match(await fixture({rows:[subject]}).render(retryQuery),/Download PDF/);
  const revoked=fixture({rows:[subject],linked:false});
  await assert.rejects(revoked.render(retryQuery),denied);
  assert.deepEqual(revoked.paths(),[member,linkedApi]);
});

test('current exact report still renders details, print and PDF and the original move back to list',async()=>{
  const f=fixture({rows:[subject]});
  const html=await f.render(childLink);
  assert.match(html,/aria-label="Released report card"/);
  assert.match(html,/Private student name from the report detail/);
  assert.match(html,/Download PDF/);
  assert.match(html,/Print report card/);
  assert.doesNotMatch(html,/A newer report version/);
  const expected=app+'?'+new URLSearchParams(listQuery);
  assert.ok(html.includes('href="'+expected.replaceAll('&','&amp;')+'">Back to released reports'));
});

test('a fresh authorized report-list render resets the earlier availability action state',async()=>{
  const f=fixture({availability:true});
  function notice(node:ReactNode):{key:string|null;ticket:string}|undefined{
    if(Array.isArray(node)){
      for(const child of node){const found=notice(child);if(found)return found;}
    }else if(isValidElement<{ticket?:string;children?:ReactNode}>(node)){
      if(typeof node.props.ticket==='string')return {key:node.key,ticket:node.props.ticket};
      return notice(node.props.children);
    }
  }
  const query={mode:'children',child:child.studentId};
  const original=notice(await f.tree(query)),refreshed=notice(await f.tree(query));
  assert.ok(original&&refreshed);
  assert.notEqual(original.ticket,refreshed.ticket);
  assert.notEqual(original.key,refreshed.key,'an earlier result must not carry over to the fresh ticket');
  assert.equal(original.ticket.includes(child.studentId),false);
  assert.deepEqual(f.paths(),[member,linkedApi,reportsApi+'/children/'+child.studentId,
    member,linkedApi,reportsApi+'/children/'+child.studentId]);
});

test('invalid released pages cannot choose a detail or expose a next-page link',async()=>{
  const repeatedTerm={...alternative,yearId:subject.yearId,termId:subject.termId};
  const clean=Array.from({length:20},(_,i)=>report(i+21,'Synthetic on-page report'));
  const notAdvanced=report(20,'Synthetic previous cursor');
  for(const rows of [[subject,{...alternative,cursor:subject.cursor.toUpperCase()}],
    [subject,repeatedTerm],
    [alternative,subject],
    [notAdvanced,subject],
    [...clean,{...clean[19],version:2}]]){
    const fail=fixture({rows});
    const html=await fail.render(childLink);
    assert.match(html,/Could not verify this page of released reports/);
    assert.match(html,/role="alert"/);
    assert.doesNotMatch(html,/Open report card|Next page|Private student name|Download PDF|Print report card|No released report cards|Check report availability/);
    const link=html.match(/href="([^"]+)">Reload released reports<\/a>/)?.[1];
    assert.ok(link);
    const url=new URL(link.replaceAll('&amp;','&'),origin);
    assert.equal(url.pathname,app);
    assert.deepEqual(Object.fromEntries(url.searchParams),listQuery);
    assert.deepEqual(fail.paths(),[member,linkedApi,reportsApi+'/children/'+child.studentId]);
    assert.match(await fixture({rows,availability:true}).render(listQuery),/Could not verify this page of released reports/);
  }
  const valid=fixture({rows:[subject,alternative]});
  assert.match(await valid.render(childLink),/Download PDF/);
  assert.equal(valid.paths().at(-1),childDetailApi);
});


test('a temporary initial report list failure permits only retries of the exact signed selection',async()=>{
  for(const scenario of [
    {query:listQuery,target:listQuery,reads:[member,linkedApi,reportsApi+'/children/'+child.studentId]},
    {query:childLink,target:listQuery,reads:[member,linkedApi,reportsApi+'/children/'+child.studentId]},
    {query:ownLink,target:ownListQuery,reads:[member,ownApi,reportsApi]},
  ]){
    for(const rawList of [503,new DOMException('Synthetic private timeout','TimeoutError')]){
      const f=fixture({rawList,availability:true});
      const html=await f.render(scenario.query);
      assert.match(html,/Could not verify this page of released reports/);
      assert.match(html,'report' in scenario.query ? /role="alert">Try the same report again/ : /role="alert">Reload the list for the same selection/);
      assert.doesNotMatch(html,/Synthetic private|Synthetic student|Private record pointer|Open report card|Next page|Download PDF|Print report card|Check report availability|No released report cards/);
      assert.deepEqual(f.paths(),scenario.reads);
      const href=html.match(/href="([^"]+)">Reload released reports<\/a>/)?.[1];
      assert.ok(href);
      const target=new URL(href.replaceAll('&amp;','&'),origin);
      assert.equal(target.pathname,app);
      assert.deepEqual(Object.fromEntries(target.searchParams),scenario.target);
      const exactHref=html.match(/href="([^"]+)">Retry this report<\/a>/)?.[1];
      if ('report' in scenario.query) {
        assert.ok(exactHref);
        const exact=new URL(exactHref.replaceAll('&amp;','&'),origin);
        assert.equal(exact.pathname,app);
        assert.deepEqual(Object.fromEntries(exact.searchParams),scenario.query);
        const ready=fixture();
        assert.match(await ready.render(Object.fromEntries(exact.searchParams)),/Download PDF/);
        const deniedRetry=fixture({linked:false,verifiedOwn:false});
        await assert.rejects(deniedRetry.render(Object.fromEntries(exact.searchParams)),denied);
        assert.deepEqual(deniedRetry.paths(),scenario.reads.slice(0,-1));
      } else {
        assert.equal(exactHref,undefined);
      }
      const linked=fixture();
      assert.match(await linked.render(Object.fromEntries(target.searchParams)),/Open report card/);
      assert.deepEqual(linked.paths(),scenario.reads);
      const revoked=fixture({linked:false,verifiedOwn:false});
      await assert.rejects(revoked.render(Object.fromEntries(target.searchParams)),denied);
      assert.deepEqual(revoked.paths(),scenario.reads.slice(0,-1));
    }
  }
});

test('initial released-list retry does not catch denials, throttling or programming failures',async()=>{
  for(const rawList of [401,403,404,429,new TypeError('Synthetic implementation failure')]){
    const f=fixture({rawList,availability:true});
    await assert.rejects(f.render(childLink),typeof rawList==='number' && rawList!==429?denied:undefined);
    assert.deepEqual(f.paths(),[member,linkedApi,reportsApi+'/children/'+child.studentId]);
  }
});

test('temporary release reproof offers only the same authorized report retry',async()=>{
  const recheck=fixture({rows:[subject],detail:404,refreshedList:503,availability:true});
  const html=await recheck.render(ownLink);
  assert.match(html,/Could not verify this released report/);
  assert.doesNotMatch(html,/A newer report version is available|Private record pointer|Synthetic private remark|Download PDF|Print report card|Check report availability/);
  assert.deepEqual(recheck.paths(),[...ownRead,reportsApi]);
  const href=html.match(/href="([^"]+)">Retry this report<\/a>/)?.[1];
  assert.ok(href);
  const target=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(target.pathname,app);
  assert.deepEqual(Object.fromEntries(target.searchParams),ownLink);
});

test('throttled release reproof offers only the same authorized report retry',async()=>{
  const recheck=fixture({rows:[subject],detail:404,refreshedList:429,availability:true});
  const html=await recheck.render(ownLink);
  assert.match(html,/Could not verify this released report/);
  assert.doesNotMatch(html,/A newer report version is available|Private record pointer|Synthetic private remark|Download PDF|Print report card|Check report availability/);
  assert.deepEqual(recheck.paths(),[...ownRead,reportsApi]);
  const href=html.match(/href="([^"]+)">Retry this report<\/a>/)?.[1];
  assert.ok(href);
  const target=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(target.pathname,app);
  assert.deepEqual(Object.fromEntries(target.searchParams),ownLink);
});

test('unreadable list JSON shows the scoped recovery without reading or revealing its body',async()=>{
  const f=fixture({rawList:'{"broken":"Private fixture bytes',availability:true});
  const html=await f.render(childLink);
  assert.match(html,/Could not verify this page of released reports/);
  assert.match(html,/Reload released reports/);
  assert.doesNotMatch(html,/Private fixture bytes|Open report card|Next page|Check report availability|Retry this report/);
  assert.deepEqual(f.paths(),[member,linkedApi,reportsApi+'/children/'+child.studentId]);
});

test('a newer release with a different template recovers only after fresh verification on the same child report page',async()=>{
  const changed={...subject,version:2,templateLabel:'Private changed template'};
  const f=fixture({rows:[subject],detail:404,refreshedList:[changed],availability:true});
  const html=await f.render(childLink);
  expectRecovery(html);
  assert.doesNotMatch(html,/Private changed template|Private record pointer/);
  assert.deepEqual(f.calls,[{path:member,query:{}},{path:linkedApi,query:{limit:'25',after:childCursor}},
    {path:reportsApi+'/children/'+child.studentId,query:{limit:'21',after:reportCursor}},
    {path:childDetailApi,query:{}},
    {path:reportsApi+'/children/'+child.studentId,query:{limit:'21',after:reportCursor}}]);
});
test('guardian exact 404 needs a newer verified row for the same scope',async()=>{
  const changed={...subject,version:2,templateLabel:'Private changed template'};
  for(const refreshedList of [[subject],[],[{...changed,yearId:id(3000)}],
    [{...changed,termId:id(3001)}],[{...changed,cursor:id(3002)}],
    [changed,changed],403,404,'{"invalid":',Response.json([changed],{status:206}),
    Response.json([changed],{headers:{'Content-Range':'items 0-0/2'}})]){
    const f=fixture({rows:[subject],detail:404,refreshedList,availability:true});
    await assert.rejects(f.render(childLink),denied);
    assert.deepEqual(f.paths(),[member,linkedApi,reportsApi+'/children/'+child.studentId,
      childDetailApi,reportsApi+'/children/'+child.studentId]);
  }
});

test('the released list identifies the verified linked child and associates the notice with that exact context',async()=>{
  const other={studentId:id(12),displayName:'Other linked student'};
  const linkedChildren=[child,other];
  for(const [current,unselected] of [[child,other],[other,child]] as const){
    const f=fixture({rows:[subject],availability:true,linkedChildren});
    const html=await f.render({mode:'children',child:current.studentId});
    assert.match(html,/<section[^>]+aria-labelledby="released-report-list-heading released-report-selection"/);
    assert.match(html,/<h2 id="released-report-list-heading">Released reports<\/h2>/);
    assert.ok(html.includes('<p id="released-report-selection" class="hint">Linked child: <strong>'+current.displayName+'</strong></p>'));
    assert.ok(!html.includes(unselected.displayName));
    assert.match(html,/<button[^>]+aria-describedby="released-report-selection"[^>]*>Check report availability<\/button>/);
    assert.deepEqual(f.paths(),[member,linkedApi,reportsApi+'/children/'+current.studentId]);
  }
  const self=fixture({availability:true,linkedChildren});
  const selfHtml=await self.render();
  assert.match(selfHtml,/<p id="released-report-selection" class="hint">Your own report cards<\/p>/);
  assert.doesNotMatch(selfHtml,/Linked child:|Other linked student/);
  const empty=fixture({rows:[],linkedChildren});
  const emptyHtml=await empty.render({mode:'children',child:other.studentId});
  assert.ok(emptyHtml.includes('Linked child: <strong>'+other.displayName+'</strong>'));
  assert.match(emptyHtml,/No released report cards/);
  assert.doesNotMatch(emptyHtml,/Check report availability/);
});

test('an unverified list or superseded release does not expose selected child name or live notice controls',async()=>{
  const malformed=fixture({rawList:'{"invalid":',availability:true});
  const stale=fixture({rows:[{...subject,version:2}],availability:true});
  for(const html of [await malformed.render(listQuery),await stale.render(childLink)]){
    assert.doesNotMatch(html,/released-report-selection|Synthetic student|Check report availability/);
  }
});

test('the linked-child chooser and exact report reject replayed children, invalid order and bad lookahead',async()=>{
  const next={studentId:id(12),displayName:'Second linked learner'};
  const visible=Array.from({length:24},(_,i)=>({studentId:id(i+11),displayName:'Linked learner '+i}));
  for(const linkedChildren of [[child,next,{...child,studentId:child.studentId.toUpperCase()}],
    [next,child],[{...next,studentId:childCursor},child],[...visible,visible[23]!]]){
    for(const query of [{mode:'children',childAfter:childCursor},childLink]){
      const f=fixture({linkedChildren,availability:true});
      await assert.rejects(f.render(query),/Unexpected linked report learner page/);
      assert.deepEqual(f.paths(),[member,linkedApi]);
    }
  }
  const f=fixture({linkedChildren:[...visible,{studentId:id(35),displayName:'Lookahead only'}]});
  const html=await f.render({mode:'children',childAfter:childCursor});
  assert.match(html,new RegExp('childAfter='+visible[23]!.studentId+'">Next page'));
  assert.doesNotMatch(html,/Lookahead only/);
  const outOfView=fixture({linkedChildren:[...visible,{studentId:id(35),displayName:'Lookahead only'}]});
  await assert.rejects(outOfView.render({...childLink,child:id(35)}),denied);
  assert.deepEqual(outOfView.paths(),[member,linkedApi]);
});

test('the private PDF rechecks exact linked-child page integrity before any released report read',async()=>{
  const blocked=fixture({linkedChildren:[child,{...child,displayName:'Wrong row on replay'}]});
  const refused=await blocked.download(childLink);
  assert.equal(refused.status,503);
  assert.equal(refused.headers.get('Cache-Control'),'private, no-store');
  assert.equal(refused.headers.get('Content-Disposition'),null);
  assert.doesNotMatch(await refused.text(),/Wrong row on replay|Synthetic student|%PDF/);
  assert.deepEqual(blocked.paths(),[member,linkedApi]);
  const intact=fixture();
  const ok=await intact.download(childLink);
  assert.equal(ok.status,200);
  assert.match(await ok.text(),/^%PDF-/);
  assert.deepEqual(intact.pdfSelections,[{cursor:subject.cursor,version:'1'}]);
  assert.equal(ok.headers.get('X-Eduverse-Report-Selection'),null);
  assert.deepEqual(intact.calls,[{path:member,query:{}},{path:linkedApi,query:{limit:'25',after:childCursor}},
    {path:reportsApi+'/children/'+child.studentId,query:{limit:'21',after:reportCursor}},
    {path:childPdfApi,query:{version:'1'}}]);
});

test('guardian PDF returns a complete exact-version stream but never relabels a ranged reply as the full report',async()=>{
  const bytes=new TextEncoder().encode('%PDF-1.4\n1 0 obj\n<< >>\nendobj\n%%EOF\n');
  const requested=[
    {path:member,query:{}},{path:linkedApi,query:{limit:'25',after:childCursor}},
    {path:reportsApi+'/children/'+child.studentId,query:{limit:'21',after:reportCursor}},
    {path:childPdfApi,query:{version:'1'}},
  ];
  for(const {status,ranged,expected} of [
    {status:200,ranged:false,expected:200},
    {status:206,ranged:false,expected:503},
    {status:200,ranged:true,expected:503},
  ]){
    const headers=new Headers({'Content-Type':'application/pdf','Content-Length':String(bytes.byteLength),
      'X-Eduverse-Report-Selection':'exact-v1','Cache-Control':'no-store'});
    if(ranged)headers.set('Content-Range','bytes 0-'+(bytes.byteLength-1)+'/'+(bytes.byteLength+1));
    const payload=new ReadableStream<Uint8Array>({start(controller){
      controller.enqueue(bytes.slice(0,11));
      controller.enqueue(bytes.slice(11));
      controller.close();
    }});
    const f=fixture({rows:[subject],pdfReply:new Response(payload,{status,headers})});
    const result=await f.download(childLink);
    assert.equal(result.status,expected);
    assert.equal(result.headers.get('Cache-Control'),'private, no-store');
    assert.deepEqual(f.calls,requested);
    if(expected===200){
      assert.equal(result.headers.get('Content-Type'),'application/pdf');
      assert.equal(result.headers.get('Content-Length'),String(bytes.byteLength));
      assert.equal(result.headers.get('Content-Disposition'),'attachment; filename="Eduverse-Report-Card.pdf"');
      assert.deepEqual(new Uint8Array(await result.arrayBuffer()),bytes);
    }else{
      assert.equal(result.headers.get('Content-Disposition'),null);
      assert.deepEqual(await result.json(),{
        message:'The report PDF is unavailable right now. You can print the report instead.',
      });
    }
  }
});

test('guardian PDF refuses a version-only or ambiguously acknowledged response, without a fallback read',async()=>{
  for(const marker of [undefined,'legacy','exact-v1, exact-v1']){
    let cancelled=0;
    const body=new ReadableStream<Uint8Array>({
      pull(controller){controller.enqueue(new TextEncoder().encode(fixturePdf));controller.close();},
      cancel(){cancelled++;},
    },{highWaterMark:0});
    const headers=new Headers({'Content-Type':'application/pdf','Cache-Control':'no-store'});
    if(marker!==undefined)headers.set('X-Eduverse-Report-Selection',marker);
    const f=fixture({rows:[subject],pdfReply:new Response(body,{headers})});
    const response=await f.download(childLink);
    assert.equal(response.status,503);
    assert.equal(response.headers.get('Cache-Control'),'private, no-store');
    assert.equal(response.headers.get('Content-Disposition'),null);
    assert.equal(response.headers.get('X-Eduverse-Report-Selection'),null);
    assert.deepEqual(await response.json(),{message:'The report PDF is unavailable right now. You can print the report instead.'});
    assert.deepEqual(f.paths(),[member,linkedApi,reportsApi+'/children/'+child.studentId,childPdfApi]);
    assert.deepEqual(f.pdfSelections,[{cursor:subject.cursor,version:'1'}]);
    assert.equal(cancelled,1);
  }
});

test('a linked exact selection that is withdrawn returns a neutral denial; own learner PDF remains version-only',async()=>{
  const withdrawn=fixture({rows:[subject],pdfReply:new Response('Stale private upstream selection',{
    status:404,headers:{'X-Eduverse-Report-Selection':'exact-v1'},
  })});
  const refused=await withdrawn.download(childLink);
  assert.equal(refused.status,404);
  assert.equal(refused.headers.get('Content-Disposition'),null);
  assert.deepEqual(await refused.json(),{message:'That exact released report is no longer available.'});
  assert.deepEqual(withdrawn.pdfSelections,[{cursor:subject.cursor,version:'1'}]);
  assert.deepEqual(withdrawn.paths(),[member,linkedApi,reportsApi+'/children/'+child.studentId,childPdfApi]);

  const f=fixture({rows:[subject]});
  const own=await f.download({mode:'student',report:subject.cursor,version:'1'});
  assert.equal(own.status,200);
  assert.equal(own.headers.get('Cache-Control'),'private, no-store');
  assert.equal(await own.text(),fixturePdf);
  assert.deepEqual(f.pdfSelections,[{cursor:null,version:null}]);
  assert.deepEqual(f.paths(),[member,ownApi,reportsApi,ownPdfApi]);
});

test('unexpected successful guardian detail cannot prove a different exact version',async()=>{
  const next={...subject,version:2};
  for(const detail of [detailFor(next),{...detailFor(subject),templateLabel:'Unexpected detail label'}]){
    const f=fixture({rows:[subject],detail,refreshedList:[next],availability:true});
    await assert.rejects(f.render(childLink),denied);
    assert.deepEqual(f.paths(),[member,linkedApi,reportsApi+'/children/'+child.studentId,childDetailApi]);
  }
});

test('temporary guardian exact 404 reconciliation keeps only scoped private retry, never legacy detail',async()=>{
  const f=fixture({rows:[subject],detail:404,refreshedList:503,availability:true});
  const html=await f.render(childLink);
  assert.match(html,/Could not verify this released report/);
  assert.doesNotMatch(html,/Synthetic student|Private student name|Download PDF|Print report card|A newer report version|Check report availability/);
  const href=html.match(/href="([^"]+)">Retry this report<[/]a>/)?.[1];
  assert.ok(href);
  const retry=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(retry.pathname,app);
  assert.deepEqual(Object.fromEntries(retry.searchParams),childLink);
  assert.deepEqual(f.paths(),[member,linkedApi,reportsApi+'/children/'+child.studentId,
    childDetailApi,reportsApi+'/children/'+child.studentId]);
  assert.deepEqual(f.exactSelections,[{cursor:subject.cursor,version:'1'}]);
});

test('guardian exact route uses the selected headers once without fallback if unavailable',async()=>{
  const f=fixture({rows:[subject],detail:404});
  await assert.rejects(f.render(childLink),denied);
  assert.deepEqual(f.exactSelections,[{cursor:subject.cursor,version:'1'}]);
  assert.deepEqual(f.paths(),[member,linkedApi,reportsApi+'/children/'+child.studentId,
    childDetailApi,reportsApi+'/children/'+child.studentId]);
});

test('only a complete linked list can select the exact historical report for detail',async()=>{
  const previous={...detailFor(),classLabel:'Original class at release'};
  const listPath=reportsApi+'/children/'+child.studentId;
  const detailPath=childDetailApi;
  for(const rawList of [
    Response.json([subject,alternative],{status:202}),
    Response.json([subject,alternative],{status:206}),
    Response.json([subject,alternative],{headers:{'Content-Range':'bytes 0-255/512','Cache-Control':'no-store'}}),
  ]){
    const f=fixture({rawList,detail:previous,availability:true});
    const html=await f.render(childLink);
    assert.match(html,/Could not verify this page of released reports/);
    assert.doesNotMatch(html,/Original class at release|Private student name|Open report card|Download PDF|Check report availability|No released report cards/);
    const retry=html.match(/href="([^"]+)">Reload released reports<[/]a>/)?.[1];
    assert.ok(retry);
    const target=new URL(retry.replaceAll('&amp;','&'),origin);
    assert.equal(target.pathname,app);
    assert.deepEqual(Object.fromEntries(target.searchParams),listQuery);
    assert.deepEqual(f.paths(),[member,linkedApi,listPath]);
  }
  const exact=fixture({rows:[subject,alternative],detail:previous});
  assert.match(await exact.render(childLink),/Original class at release/);
  assert.deepEqual(exact.paths(),[member,linkedApi,listPath,detailPath]);
});

test('an unavailable linked-child chooser can reopen only its same school and cursor after fresh authorization',async()=>{
  for(const linkedReply of [502,503,504,new DOMException('Private linked-child upstream reason','TimeoutError')]){
    for(const childAfter of [undefined,id(10)]){
      const query={mode:'children',...(childAfter?{childAfter}:{})};
      const down=fixture({linkedReply,availability:true});
      const html=await down.render(query);
      assert.match(html,/Could not verify linked students/);
      assert.match(html,/role="alert">No linked student or report was opened\./);
      assert.doesNotMatch(html,/Private linked-child upstream reason|Synthetic student|Download PDF|Open report card|Check report availability|View reports|No linked children|Next page/);
      assert.deepEqual(down.calls,[{path:member,query:{}},
        {path:linkedApi,query:{limit:'25',...(childAfter?{after:childAfter}:{})}}]);
      const link=html.match(/href="([^"]+)">Retry this linked student page<\/a>/)?.[1];
      assert.ok(link);
      const url=new URL(link.replaceAll('&amp;','&'),origin);
      assert.equal(url.origin,origin);
      assert.equal(url.pathname,app);
      const target=Object.fromEntries(url.searchParams);
      assert.deepEqual(target,query);
      const ready=fixture(),recovered=await ready.render(target);
      assert.match(recovered,/Choose a linked child/);
      assert.match(recovered,/View reports for Synthetic student/);
      assert.deepEqual(ready.calls,down.calls);
      assert.doesNotMatch(recovered,/Could not verify linked students|Open report card|Download PDF/);
      const revoked=fixture({linkedReply:403});
      await assert.rejects(revoked.render(target),denied);
      assert.deepEqual(revoked.calls,down.calls);
      const leftSchool=fixture({membership:false});
      await assert.rejects(leftSchool.render(target),denied);
      assert.deepEqual(leftSchool.paths(),[member]);
    }
  }
});

test('linked-child chooser recovery excludes authority failures, malformed scope and unexpected failures',async()=>{
  for(const linkedReply of [401,403,404]){
    const lost=fixture({linkedReply});
    await assert.rejects(lost.render({mode:'children',childAfter:id(10)}),denied);
    assert.deepEqual(lost.paths(),[member,linkedApi]);
  }
  for(const query of [{mode:'children',childAfter:'invalid'},{mode:'children',childAfter:[id(10),id(10)]}]){
    const invalid=fixture({linkedReply:503});
    await assert.rejects(invalid.render(query),denied);
    assert.deepEqual(invalid.paths(),[member]);
  }
  const unexpected=fixture({linkedReply:500});
  await assert.rejects(unexpected.render({mode:'children'}),
    (error:unknown)=>typeof error==='object'&&error!==null&&'status' in error&&error.status===500);
  assert.deepEqual(unexpected.paths(),[member,linkedApi]);
});

test('a ranged 200 guardian detail cannot certify a matching released report even when its JSON is well formed',async()=>{
  let decoded=0;
  const original={...detailFor(),classLabel:'Original class at release'};
  const reply=Response.json(original,{status:200,headers:{'Content-Range':'bytes 0-255/512'}});
  const parse=reply.json.bind(reply);
  reply.json=async()=>{decoded++;return parse();};
  const f=fixture({rows:[subject],detail:reply,availability:true});
  const html=await f.render(childLink);
  assert.match(html,/Could not verify this released report/);
  assert.doesNotMatch(html,/Original class at release|Private student name|Download PDF|Print report card|Check report availability|A newer report version/);
  assert.equal(decoded,0);
  const paths=[member,linkedApi,reportsApi+'/children/'+child.studentId,childDetailApi];
  assert.deepEqual(f.paths(),paths);
  const href=html.match(/href="([^"]+)">Retry this report<[/]a>/)?.[1];
  assert.ok(href);
  const retry=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(retry.pathname,app);
  const retryQuery=Object.fromEntries(retry.searchParams);
  assert.deepEqual(retryQuery,childLink);
  const backHref=html.match(/href="([^"]+)">Back to released reports<[/]a>/)?.[1];
  assert.ok(backHref);
  assert.deepEqual(Object.fromEntries(new URL(backHref.replaceAll('&amp;','&'),origin).searchParams),listQuery);
  const fresh=fixture({rows:[subject],detail:original});
  const exact=await fresh.render(retryQuery);
  assert.match(exact,/Original class at release/);
  assert.match(exact,/Download PDF/);
  assert.deepEqual(fresh.paths(),paths);
  const revoked=fixture({linked:false});
  await assert.rejects(revoked.render(retryQuery),denied);
  assert.deepEqual(revoked.paths(),[member,linkedApi]);
});

test('the exact released report links directly to each included section before the long result list',async()=>{
  const detail={...detailFor(),sections:[
    {kind:'EXAM_RESULTS',heading:'Assessment results'},
    {kind:'ATTENDANCE_SUMMARY',heading:'School record'},
    {kind:'TEACHER_REMARKS',heading:'School record'},
  ],exams:Array.from({length:100},(_,index)=>({examTitle:'Synthetic exam '+(index+1),subjectLabel:'Mathematics',
    status:'SCORED',points:9,maximumPoints:10})),attendance:[{status:'PRESENT',recordedDays:10}]};
  const f=fixture({rows:[subject],detail:Response.json(detail,{headers:{'Cache-Control':'no-store'}})});
  const html=await f.render(childLink);
  const navigation=html.match(/<nav[^>]*aria-label="Jump to a report section"[^>]*>(.*?)<\/nav>/)?.[1];
  assert.ok(navigation);
  assert.ok(html.indexOf(navigation)<html.indexOf('Synthetic exam 1</strong>'));
  assert.match(html,/Synthetic exam 100<\/strong>/);
  assert.deepEqual(Array.from(navigation.matchAll(/<a href="(#report-[A-Z_]+)">([^<]+)<\/a>/g),([,href,label])=>[href,label]),[
    ['#report-EXAM_RESULTS','Assessment results · Exam results'],
    ['#report-ATTENDANCE_SUMMARY','School record · Attendance summary'],
    ['#report-TEACHER_REMARKS','School record · Teacher remarks'],
  ]);
  for(const {kind,heading} of detail.sections){
    const target='report-'+kind;
    assert.equal(html.split('id="'+target+'"').length,2);
    assert.ok(html.includes('aria-labelledby="'+target+'"'));
    assert.ok(html.includes('<h3 id="'+target+'" tabindex="-1">'+heading+'</h3>'));
  }
  assert.doesNotMatch(html,/report-PRINCIPAL_REMARKS/);
  assert.deepEqual(f.paths(),[member,linkedApi,reportsApi+'/children/'+child.studentId,childDetailApi]);
  const oneSection=await fixture({rows:[subject]}).render(childLink);
  assert.doesNotMatch(oneSection,/Jump to a report section/);
  const unverified=await fixture({rows:[subject],detail:503}).render(childLink);
  assert.doesNotMatch(unverified,/Jump to a report section|School record|Synthetic exam/);
  await assert.rejects(fixture({rows:[subject],linked:false}).render(childLink),denied);
});

test('report entry keeps only independently verified choices when the other role check is temporarily unavailable',async()=>{
  for(const [inputs,showsGuardian,showsOwn] of [
    [{ownReply:503},true,false],
    [{linkedReply:new DOMException('Private child timeout','TimeoutError')},false,true],
    [{linked:false,ownReply:502},false,false],
    [{ownReply:503,linkedReply:504},false,false],
  ] as const){
    const f=fixture({availability:true,...inputs});
    const html=await f.render({});
    assert.equal(html.includes('>Choose a linked child</a>'),showsGuardian);
    assert.equal(html.includes('>View my report cards</a>'),showsOwn);
    assert.match(html,/Could not verify all report choices/);
    const retry=html.match(/href="([^"]+)">Retry report choices<\/a>/)?.[1];
    assert.equal(retry,app);
    assert.doesNotMatch(html,/Synthetic student|Private own-student|Private child timeout|Open report card|Download PDF|Check report availability/);
    assert.deepEqual(f.calls,[{path:member,query:{}},{path:ownApi,query:{}},{path:linkedApi,query:{limit:'1'}}]);

    // A manual request to the exact chooser runs both current role checks again.
    const current=fixture({verifiedOwn:false});
    assert.match(await current.render(Object.fromEntries(new URL(retry!,origin).searchParams)),/>Choose a linked child<\/a>/);
    assert.deepEqual(current.paths(),[member,ownApi,linkedApi]);
    const chosen=fixture({linked:false,verifiedOwn:false});
    await assert.rejects(chosen.render({mode:'children',child:child.studentId}),denied);
    assert.deepEqual(chosen.paths(),[member,linkedApi]);
  }
});

test('default report chooser never softens stale session, malformed reads or no role, and exact linked outages remain neutral',async()=>{
  for(const inputs of [{ownReply:401,linkedReply:503},{ownReply:503,linkedReply:401},
    {verifiedOwn:false,linked:false},{ownReply:403,linkedReply:404}] as const){
    const f=fixture(inputs);
    await assert.rejects(f.render({}),denied);
    assert.deepEqual(f.paths(),[member,ownApi,linkedApi]);
  }
  const unknown=new TypeError('Unexpected read error');
  await assert.rejects(fixture({ownReply:unknown}).render({}),unknown);
  await assert.rejects(fixture({ownReply:503}).render({mode:'student'}),{status:503});
  for(const status of [502,504]){
    const selected=fixture({linkedReply:status,availability:true});
    const query={mode:'children',child:child.studentId};
    const neutral=await selected.render(query);
    assert.match(neutral,/Could not verify linked students/);
    assert.match(neutral,/No linked student or report was opened/);
    assert.doesNotMatch(neutral,/Private linked-child upstream reason|Synthetic student|Private student name|Open report card|Download PDF|Print report card|Check report availability/);
    const retry=neutral.match(/href="([^"]+)">Retry this selection<[/]a>/)?.[1];
    assert.ok(retry);
    const target=new URL(retry.replaceAll('&amp;','&'),origin);
    assert.equal(target.pathname,app);
    assert.deepEqual(Object.fromEntries(target.searchParams),query);
    assert.deepEqual(selected.calls,[{path:member,query:{}},{path:linkedApi,query:{limit:'25'}}]);
    assert.deepEqual(selected.exactSelections,[]);
    assert.deepEqual(selected.pdfSelections,[]);
  }
  const healthy=await fixture().render({});
  assert.match(healthy,/>Choose a linked child<\/a>/);
  assert.match(healthy,/>View my report cards<\/a>/);
  assert.doesNotMatch(healthy,/Retry report choices/);
});


test('matching cached detail does not open a report and the same exact revision can be manually rechecked',async()=>{
  const ownQuery={mode:'student',after:reportCursor,report:subject.cursor,version:'1'};
  for(const query of [childLink,ownQuery]){
    const isChild=query.mode==='children';
    const exactPaths=[member,isChild?linkedApi:ownApi,isChild?reportsApi+'/children/'+child.studentId:reportsApi,
      isChild?childDetailApi:ownDetailApi];
    for(const headers of [{},{'Cache-Control':'private, max-age=60'},
      {'Cache-Control':'private="example, no-store, other"'}] as HeadersInit[]){
      let decoded=0;
      const reply=Response.json(detailFor(),{headers});
      const parse=reply.json.bind(reply);
      reply.json=async()=>{decoded++;return parse();};
      const f=fixture({rows:[subject],detail:reply,availability:true});
      const html=await f.render(query);
      assert.match(html,/Could not verify this released report/);
      assert.doesNotMatch(html,/Private student name|Synthetic private remark|Download PDF|Print report card|Open current released report|Check report availability/);
      assert.equal(decoded,0);
      assert.deepEqual(f.paths(),exactPaths);
      const href=html.match(/href="([^"]+)">Retry this report<\/a>/)?.[1];
      assert.ok(href);
      const target=new URL(href.replaceAll('&amp;','&'),origin);
      assert.equal(target.pathname,app);
      assert.deepEqual(Object.fromEntries(target.searchParams),query);
      const good=fixture({rows:[subject],detail:Response.json(detailFor(),{headers:{'Cache-Control':'private, No-Store'}})});
      const fresh=await good.render(Object.fromEntries(target.searchParams));
      assert.match(fresh,/Private student name from the report detail/);
      assert.match(fresh,/Download PDF/);
      assert.deepEqual(good.paths(),exactPaths);
    }
  }
});

import assert from 'node:assert/strict';
import {test} from 'node:test';
import {readFileSync,existsSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname,resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
import {compileFunction} from 'node:vm';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import {announcementDraftInput,announcementEditInput,announcementPublicationInput,announcementScope,exactAnnouncementQuery,
  matchesAnnouncementScope,nextAnnouncementState,scopedAnnouncementPath,staffAnnouncementCapabilitySchema,staffAnnouncementQuery,staffAnnouncementSchema}
  from '../lib/staff-announcement-contracts.ts';
const school='836fe27e-a88d-4222-9ecf-fa8e8f5a450d',year='67535cbf-1883-4b7d-b298-0a4a7286624b',
  schoolClass='f4201db5-1766-4504-8348-93dfd8349f56',id='1bfcfcea-870d-4989-a071-c85d17f2d0f5';
const classScope={school,year,schoolClass};
test('announcement scope is either exact year+class or explicitly school-wide',()=>{
  assert.equal(announcementScope.safeParse({school,year,schoolClass:null}).success,false);
  assert.equal(staffAnnouncementQuery.safeParse({schoolClass}).success,false);
  assert.equal(staffAnnouncementQuery.safeParse({year,after:id}).success,false);
  assert.equal(exactAnnouncementQuery.safeParse({year}).success,false);
  assert.equal(exactAnnouncementQuery.safeParse({year,schoolClass,after:id}).success,false);
  assert.deepEqual(exactAnnouncementQuery.parse({year,schoolClass,edit:'draft'}),{year,schoolClass,edit:'draft'});
  for(const edit of ['yes',['draft','draft']]){
    assert.equal(exactAnnouncementQuery.safeParse({year,schoolClass,edit}).success,false);
  }
  assert.equal(scopedAnnouncementPath(classScope,id),'/workspace/'+school+'/announcements/'+id+'?year='+year+'&schoolClass='+schoolClass);
  assert(matchesAnnouncementScope(classScope,{yearId:year,classId:schoolClass}));
  assert(!matchesAnnouncementScope(classScope,{yearId:null,classId:null}));
});
test('draft text remains plain and scope cannot be changed by edit payload',()=>{
  assert.deepEqual(announcementDraftInput.parse({title:' Notice ',body:'<em>Plain</em>\nNext line'}),{title:'Notice',body:'<em>Plain</em>\nNext line'});
  assert.equal(announcementEditInput.safeParse({title:'Notice',body:'X\u0001Y',expectedRevision:'0'}).success,false);
  assert.equal(announcementEditInput.safeParse({title:'Notice',body:'Plain',expectedRevision:'0',yearId:year}).success,false);
  assert.equal(announcementDraftInput.safeParse({title:'Notice',body:'a'.repeat(8001)}).success,false);
});
test('publishing and withdrawal only accept exact revisions and status is terminal',()=>{
  assert.equal(nextAnnouncementState('DRAFT'),'PUBLISHED');
  assert.equal(nextAnnouncementState('PUBLISHED'),'WITHDRAWN');
  assert.equal(nextAnnouncementState('WITHDRAWN'),null);
  assert.equal(announcementPublicationInput.safeParse({state:'DRAFT',expectedRevision:'0'}).success,false);
  assert.equal(announcementPublicationInput.safeParse({state:'WITHDRAWN',expectedRevision:'9007199254740991'}).success,false);
  assert.equal(staffAnnouncementCapabilitySchema.safeParse({canRead:true,canManage:false,schoolWideManage:true}).success,false);
});
test('transported announcement drops identity fields and binds published dates to status',()=>{
  const notice={id,yearId:year,classId:schoolClass,title:'Notice',body:'Plain',revision:0,state:'DRAFT',publishedAt:null};
  assert.deepEqual(staffAnnouncementSchema.parse({...notice,actor:'hidden',recipient:'hidden'}),notice);
  assert.equal(staffAnnouncementSchema.safeParse({...notice,state:'WITHDRAWN'}).success,false);
  assert(staffAnnouncementSchema.safeParse({...notice,state:'WITHDRAWN',publishedAt:'2026-11-26T09:00:00Z'}).success);
});


const web=fileURLToPath(new URL('../',import.meta.url)), external=createRequire(import.meta.url);
const where='app/workspace/[schoolId]/announcements';
const origin='https://eduverse.example';
const api='/api/v1/schools/'+school;
const yearApi=api+'/academic-years';
const classApi=yearApi+'/'+year+'/classes';
const caps=api+'/announcements/capabilities';
const listApi=api+'/announcements',itemApi=listApi+'/'+id,assignedApi=api+'/my-classes';
type Query=Record<string,string|string[]|undefined>;
const schoolFixture={id:school,slug:'synthetic-school',displayName:'Synthetic school'};
const item={id,yearId:year,classId:schoolClass,title:'Synthetic existing draft',body:'Synthetic exact private text',
  revision:3,state:'DRAFT',publishedAt:null};
const published={...item,title:'Synthetic later published announcement',state:'PUBLISHED',publishedAt:'2026-11-26T09:00:00Z'};
const firstPage=Array.from({length:24},(_,i)=>({...published,id:'0bfcfcea-870d-4989-a071-'+String(i+1).padStart(12,'0'),
  title:'Synthetic earlier announcement '+(i+1)}));
const anchor=firstPage.at(-1)!.id;
const denied=new Error('Synthetic unavailable'), signedOut=new Error('Synthetic sign-in');
const query={year,schoolClass};
const member='/api/v1/me/schools';
const reads=[member,caps,yearApi,classApi,itemApi];

function announcementFixture(options:{reply?:Response;publicationReply?:Response;createReply?:Response;draftReply?:Response;current?:typeof item|typeof published;
    manage?:boolean;changed?:boolean;assignedOnly?:boolean;assignment?:boolean;realEditor?:boolean;realPublication?:boolean;realCreation?:boolean}={}){
  const calls:{path:string;method:string;query:Record<string,string>;body?:string}[]=[],revalidations:string[]=[];
  let publicationState:Awaited<ReturnType<typeof import('../app/workspace/[schoolId]/announcements/actions.ts').reviewAnnouncementPublication>>|undefined;
  let creationState:Awaited<ReturnType<typeof import('../app/workspace/[schoolId]/announcements/actions.ts').makeAnnouncementDraft>>|undefined;
  const loaded=new Map<string,Record<string,unknown>>();
  const manage=options.manage??true;
  const fetchFixture:typeof fetch=async(url,request)=>{
    assert.ok(url instanceof URL);
    assert.equal(url.origin,'http://127.0.0.1:8080');
    assert.equal(request?.cache,'no-store');
    assert.equal(new Headers(request?.headers).get('Authorization'),'Bearer synthetic-staff-announcement');
    const path=url.pathname,method=request?.method??'GET';
    calls.push({path,method,query:Object.fromEntries(url.searchParams),body:typeof request?.body==='string'?request.body:undefined});
    if(path===member)return Response.json([{...schoolFixture,permissions:options.assignedOnly?['announcements.read']:
      ['academics.read','announcements.read',...(manage?['academics.manage','announcements.manage']:[])]}]);
    if(path===caps)return Response.json({canRead:true,canManage:manage,schoolWideManage:manage});
    if(path===assignedApi)return Response.json(options.assignment===false?[]:[{yearId:year,classId:schoolClass,
      label:'Synthetic class',section:'A',yearLabel:'Synthetic year',startsOn:'2026-01-01',endsOn:'2026-12-31',
      attendanceAvailable:false,canMarkAttendance:false}]);
    if(path===listApi){
      if(method==='POST')return options.createReply??Response.json({...item,revision:0,title:'New draft',body:'New exact text'},{status:201});
      assert.equal(method,'GET');
      const cursor=url.searchParams.get('after');
      assert.deepEqual(Object.fromEntries(url.searchParams),{...query,limit:'25',...(cursor?{after:cursor}:{})});
      assert.ok(cursor===null||cursor===anchor);
      return Response.json(cursor?[published]:[...firstPage,published]);
    }
    if(path===yearApi)return Response.json([{id:year,label:'Synthetic year',startsOn:'2026-01-01',endsOn:'2026-12-31'}]);
    if(path===classApi)return Response.json([{id:schoolClass,yearId:year,label:'Synthetic class',section:'A'}]);
    assert.deepEqual(Object.fromEntries(url.searchParams),query);
    if(path===itemApi){assert.equal(method,'GET');return options.reply??Response.json(
      options.current??(options.assignedOnly?published:options.changed?{...item,revision:4}:item));}
    assert.equal(method,'PUT');
    if(path===itemApi+'/draft')return options.draftReply??Response.json({...item,revision:4,title:'Edited draft',body:'Edited exact text'});
    assert.equal(path,itemApi+'/publication');
    return options.publicationReply??Response.json({...item,revision:4,state:'PUBLISHED',publishedAt:'2026-11-26T09:00:00Z'});
  };
  function load(file:string):Record<string,unknown>{
    const prior=loaded.get(file);
    if(prior)return prior;
    const module={exports:{}};
    loaded.set(file,module.exports);
    const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file,reportDiagnostics:true,
      compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,
        esModuleInterop:true,ignoreDeprecations:'6.0'}});
    assert.deepEqual(diagnostics,[]);
    const importer=(name:string):unknown=>{
      if(name==='server-only'||name.endsWith('.module.css'))return {};
      if(name==='next/navigation')return {notFound:()=>{throw denied;},redirect:(url:string)=>{assert.equal(url,'/workspace');throw signedOut;}};
      if(name==='next/headers')return {headers:async()=>new Headers({origin})};
      if(name==='next/cache')return {revalidatePath:(path:string)=>revalidations.push(path)};
      if(name==='next/link')return ({children,href}:{children?:ReactNode;href:string})=>createElement('a',{href},children);
      if(name==='react'&&(options.realPublication||options.realCreation))return {...external(name),
        useActionState:(_action:unknown,initial:unknown)=>[(options.realCreation?creationState:publicationState)??initial,()=>{},false]};
      if(!name.startsWith('.'))return external(name);
      const path=resolve(dirname(file),name);
      if(path===resolve(web,'lib/auth'))return {sessionToken:async()=>'synthetic-staff-announcement',appOrigin:()=>origin};
      if(path===resolve(web,where,'forms')&&!options.realEditor&&!options.realPublication&&!options.realCreation)return {
        EditAnnouncementDraft:()=>createElement('p',null,'Synthetic editor marker'),
        AnnouncePublication:()=>createElement('p',null,'Synthetic publication review marker'),
      };
      return load([path,path+'.ts',path+'.tsx'].find(existsSync)??path);
    };
    compileFunction(outputText,['require','module','exports','fetch','process'],{filename:file})(
      importer,module,module.exports,fetchFixture,{env:{EDUVERSE_API_ORIGIN:'http://127.0.0.1:8080'}});
    return module.exports;
  }
  const actions=load(resolve(web,where,'actions.ts')) as typeof import('../app/workspace/[schoolId]/announcements/actions.ts');
  const page=load(resolve(web,where,'[noticeId]/page.tsx')) as typeof import('../app/workspace/[schoolId]/announcements/[noticeId]/page.tsx');
  const submit=(operation:'draft'|'publication',state:'PUBLISHED'|'WITHDRAWN'='PUBLISHED')=>{
    const form=new FormData();
    form.set('expectedRevision','3');
    if(operation==='draft'){
      form.set('title','Edited draft');form.set('body','Edited exact text');
      return actions.reviseAnnouncementDraft(classScope,id,form);
    }
    form.set('confirm','yes');form.set('state',state);
    return actions.reviewAnnouncementPublication(classScope,id,form).then((result)=>{publicationState=result;return result;});
  };
  const create=()=>{
    const form=new FormData();
    form.set('title','New draft');form.set('body','New exact text');
    return actions.makeAnnouncementDraft(classScope,form).then((result)=>{creationState=result;return result;});
  };
  return {calls,revalidations,submit,create,async renderList(search:Query=query){
    const list=load(resolve(web,where,'page.tsx')) as typeof import('../app/workspace/[schoolId]/announcements/page.tsx');
    return renderToStaticMarkup(await list.default({params:Promise.resolve({schoolId:school}),searchParams:Promise.resolve(search)}));
  },async render(selected:{id:string;query:Query}={id,query}){
    return renderToStaticMarkup(await page.default({params:Promise.resolve({schoolId:school,noticeId:selected.id}),
      searchParams:Promise.resolve(selected.query)}));
  },paths:()=>calls.map(({path})=>path)};
}
const incompleteOptions=[{status:202},{status:206},{status:200,headers:{'Content-Range':'bytes 0-99/200'}}] satisfies ResponseInit[];
function incompleteNotice(options:ResponseInit){
  const reply=Response.json(item,options);
  const parse=reply.json.bind(reply);
  let count=0;
  reply.json=async()=>{count++;return parse();};
  return {reply,parsed:()=>count};
}

test('an incomplete staff draft read hides its unconfirmed text and all mutation controls',async()=>{
  for(const envelope of incompleteOptions){
    const {reply,parsed}=incompleteNotice(envelope),f=announcementFixture({reply});
    const unavailable=await f.render();
    assert.match(unavailable,/Could not verify this announcement/);
    assert.doesNotMatch(unavailable,/Synthetic exact private text|Synthetic existing draft|Synthetic editor marker|Synthetic publication review marker|Published in Eduverse/);
    assert.equal(parsed(),0);
    const href=unavailable.match(/href="([^"]+)">Check this announcement again<[/]a>/)?.[1];
    assert.ok(href);
    const fresh=new URL(href.replaceAll('&amp;','&'),origin);
    assert.equal(fresh.pathname,scopedAnnouncementPath(classScope,id).split('?')[0]);
    assert.deepEqual(Object.fromEntries(fresh.searchParams),query);
    assert.deepEqual(f.paths(),reads);
    assert.deepEqual(f.calls.at(-1)?.query,query);
    const loaded=announcementFixture();
    const normal=await loaded.render({id:fresh.pathname.split('/').at(-1)!,query:Object.fromEntries(fresh.searchParams) as typeof query});
    assert.match(normal,/Synthetic existing draft/);
    assert.match(normal,/Synthetic exact private text/);
    assert.doesNotMatch(normal,/Synthetic editor marker/);
    assert.match(normal,/Synthetic publication review marker/);
    assert.deepEqual(loaded.paths(),reads);
    const edit=announcementHref(normal,'Edit private draft');
    assert.equal(edit.path,fresh.pathname);
    assert.deepEqual(edit.query,{...query,edit:'draft'});
    const managedEdit=announcementFixture();
    const editor=await managedEdit.render({id,query:edit.query});
    assert.match(editor,/Synthetic editor marker/);
    assert.doesNotMatch(editor,/Synthetic publication review marker/);
    assert.deepEqual(managedEdit.paths(),reads);
    assert.deepEqual(managedEdit.calls.at(-1)?.query,query);
    const incompleteEdit=announcementFixture({reply:incompleteNotice(envelope).reply});
    const recovery=await incompleteEdit.render({id,query:edit.query});
    assert.doesNotMatch(recovery,/Synthetic editor marker|Synthetic publication review marker|Synthetic exact private text/);
    assert.deepEqual(announcementHref(recovery,'Check this announcement again'),edit);
  }
});

test('an incomplete exact revision is not a draft or publication write preflight',async()=>{
  for(const operation of ['draft','publication'] as const){
    for(const envelope of incompleteOptions){
      const {reply,parsed}=incompleteNotice(envelope),f=announcementFixture({reply});
      assert.equal((await f.submit(operation)).kind,'stale');
      assert.equal(parsed(),0);
      assert.deepEqual(f.paths(),reads);
      assert.ok(f.calls.every(({method,body})=>method==='GET'&&body===undefined));
      assert.deepEqual(f.revalidations,[]);
    }
    const normal=announcementFixture();
    assert.equal((await normal.submit(operation)).kind,'success');
    assert.deepEqual(normal.paths(),[...reads,itemApi+'/'+operation]);
    assert.equal(normal.calls.at(-1)?.method,'PUT');
    assert.deepEqual(normal.calls.at(-1)?.query,query);
    const changed=announcementFixture({changed:true});
    assert.equal((await changed.submit(operation)).kind,'stale');
    assert.deepEqual(changed.paths(),reads);
  }
});

test('hard exact announcement failures and read-only draft access have no recovery or mutation',async()=>{
  for(const [status,reason] of [[401,signedOut],[403,denied],[404,denied],[503,{status:503}]] as const){
    const f=announcementFixture({reply:new Response(null,{status})});
    await assert.rejects(f.render(),reason);
    assert.deepEqual(f.paths(),reads);
  }
  const reader=announcementFixture({manage:false});
  await assert.rejects(reader.render(),denied);
  assert.deepEqual(reader.paths(),reads);
  const truncated=announcementFixture({manage:false,reply:incompleteNotice(incompleteOptions[0]!).reply});
  await assert.rejects(truncated.render(),denied);
  const wrong=announcementFixture({reply:Response.json({...item,id:school})});
  await assert.rejects(wrong.render(),/Unexpected announcement/);
});


function announcementHref(html:string,caption:string){
  const link=Array.from(html.matchAll(/<a ([^>]*)>([^<]+)<[/]a>/g)).find(([, ,label])=>label===caption);
  assert.ok(link,'Missing link '+caption);
  const href=link[1]?.match(/href="([^"]+)"/)?.[1];
  assert.ok(href);
  const url=new URL(href.replaceAll('&amp;','&'),origin);
  assert.equal(url.origin,origin);
  return {path:url.pathname,query:Object.fromEntries(url.searchParams)};
}

test('assigned read-only staff can return from an exact published notice to the same class audience page',async()=>{
  const f=announcementFixture({manage:false,assignedOnly:true});
  const first=await f.renderList();
  assert.doesNotMatch(first,/Synthetic later published announcement/);
  const more=announcementHref(first,'Next page');
  assert.deepEqual(more.query,{...query,after:anchor});
  const later=await f.renderList(more.query);
  const note=announcementHref(later,published.title);
  assert.deepEqual(note.query,{...query,listAfter:anchor});
  const exact=await f.render({id:note.path.split('/').at(-1)!,query:note.query});
  assert.match(exact,/Synthetic later published announcement/);
  assert.doesNotMatch(exact,/Synthetic editor marker|Synthetic publication review marker/);
  assert.deepEqual(f.calls.at(-1),{path:itemApi,method:'GET',query,body:undefined});
  assert.deepEqual(announcementHref(exact,'Back to announcements for this audience'),more);
  const original=await f.renderList(announcementHref(exact,'Back to announcements for this audience').query);
  assert.match(original,/Synthetic later published announcement/);
  assert.doesNotMatch(original,/Synthetic earlier announcement/);
  assert.ok(f.calls.every(({method,body})=>method==='GET'&&body===undefined));
  assert.deepEqual(f.revalidations,[]);
});


test('carried list context grants nothing on invalid hint, removed assignment or incomplete exact response',async()=>{
  for(const listAfter of [[anchor,anchor],'//foreign.example']){
    const f=announcementFixture({manage:false,assignedOnly:true});
    await assert.rejects(f.render({id,query:{...query,listAfter}}),denied);
    assert.deepEqual(f.calls,[]);
  }
  const stale=announcementFixture({manage:false,assignedOnly:true,assignment:false});
  await assert.rejects(stale.render({id,query:{...query,listAfter:anchor}}),denied);
  assert.deepEqual(stale.paths(),[member,caps,assignedApi]);
  const incomplete=announcementFixture({reply:incompleteNotice({status:206}).reply});
  const neutral=await incomplete.render({id,query:{...query,listAfter:anchor}});
  assert.match(neutral,/Could not verify this announcement/);
  assert.doesNotMatch(neutral,/Synthetic exact private text|Synthetic editor marker|Synthetic publication review marker/);
  assert.deepEqual(announcementHref(neutral,'Check this announcement again').query,{...query,listAfter:anchor});
  assert.deepEqual(announcementHref(neutral,'Back to announcements for this audience').query,{...query,after:anchor});
  assert.deepEqual(incomplete.calls.at(-1)?.query,query);
  assert.ok(incomplete.calls.every(({method})=>method==='GET'));
});

for(const state of ['PUBLISHED','WITHDRAWN'] as const){
  test('native '+state.toLowerCase()+' receipt preserves the exact reviewed announcement source',async()=>{
    const current=state==='PUBLISHED'?item:published;
    const confirmed={...current,state,revision:current.revision+1,publishedAt:'2026-11-26T09:00:00Z'};
    const altered=[
      ...(state==='WITHDRAWN'?[{...confirmed,publishedAt:'2026-11-27T09:00:00Z'}]:[]),
      {...confirmed,title:'Synthetic unseen title'},
      {...confirmed,body:'Synthetic unseen body'},
    ];
    for(const mismatch of altered){
      const f=announcementFixture({current,publicationReply:Response.json(mismatch)});
      const result=await f.submit('publication',state);
      assert.equal(result.kind,'stale');
      assert.match(result.message??'',/could not be confirmed. Reload the exact announcement/);
      assert.doesNotMatch(result.message??'',/Synthetic unseen|Published in Eduverse only|withdrawn permanently/);
      assert.deepEqual(f.paths(),[...reads,itemApi+'/publication']);
      assert.deepEqual(f.calls.at(-1),{path:itemApi+'/publication',method:'PUT',query,
        body:JSON.stringify({state,expectedRevision:current.revision})});
      assert.deepEqual(f.revalidations,[]);
    }
    const f=announcementFixture({current,publicationReply:Response.json(confirmed)});
    assert.equal((await f.submit('publication',state)).kind,'success');
    assert.deepEqual(f.paths(),[...reads,itemApi+'/publication']);
    assert.equal(f.revalidations.length,2);
  });
}

for(const state of ['PUBLISHED','WITHDRAWN'] as const){
  test('staff cannot confirm '+state.toLowerCase()+' from an incomplete publication reply or repeat the write automatically',async()=>{
    const current=state==='PUBLISHED'?item:published;
    const confirmed={...current,state,revision:current.revision+1,publishedAt:'2026-11-26T09:00:00Z'};
    const uncertain:ResponseInit[]=[
      {status:202},
      {status:206},
      {status:200,headers:{'Content-Range':'bytes 0-10/512'}},
      {status:200,headers:{'Content-Type':'text/plain'}},
      {status:200,headers:{'Content-Type':'application/json, text/plain'}},
    ];
    for(const init of uncertain){
      const reply=Response.json(confirmed,init);
      const f=announcementFixture({current,publicationReply:reply});
      assert.deepEqual(await f.submit('publication',state),{kind:'stale',
        message:'The change could not be confirmed. Reload the exact announcement before trying again.'});
      assert.deepEqual(f.paths(),[...reads,itemApi+'/publication']);
      assert.deepEqual(f.calls.at(-1),{path:itemApi+'/publication',method:'PUT',query,
        body:JSON.stringify({state,expectedRevision:current.revision})});
      assert.deepEqual(f.revalidations,[]);
      assert.equal(reply.bodyUsed,true);
    }
    const complete=announcementFixture({current,publicationReply:Response.json(confirmed,
      {headers:{'Content-Type':'Application/JSON; charset=utf-8'}})});
    assert.equal((await complete.submit('publication',state)).kind,'success');
    assert.deepEqual(complete.paths(),[...reads,itemApi+'/publication']);
    assert.equal(complete.revalidations.length,2);
  });
}



test('the exact draft awaits hydration before its controlled server-rendered text can be edited',async()=>{
  const f=announcementFixture({realEditor:true});
  const markup=await f.render({id,query:{...query,edit:'draft'}});
  assert.match(markup,/aria-label="Edit announcement draft"/);
  const title=markup.match(/<input(?=[^>]*name="title")[^>]*>/)?.[0];
  const body=markup.match(/<textarea(?=[^>]*name="body")[^>]*>/)?.[0];
  assert.match(title??'',/\breadOnly=""/);
  assert.match(body??'',/\breadOnly=""/);
  const save=markup.match(/<button[^>]*>Save announcement text<[/]button>/)?.[0];
  assert.match(save??'',/\bdisabled=""/);
  assert.deepEqual(announcementHref(markup,'Review saved draft').query,query);
  assert.doesNotMatch(markup,/discards unsaved text|Review announcement publication/);
  assert.deepEqual(f.paths(),reads);
  assert.ok(f.calls.every(({method})=>method==='GET'));
});

for(const operation of ['create','edit'] as const){
  test('the staff draft '+operation+' requires the complete native receipt and does not repeat an unconfirmed write',async()=>{
    const created=operation==='create';
    const expectedStatus=created?201:200;
    const expectedDraft={...item,revision:created?0:4,title:created?'New draft':'Edited draft',
      body:created?'New exact text':'Edited exact text'};
    const expectedPath=created?listApi:itemApi+'/draft';
    const explore=(reply:Response)=>announcementFixture(created?{createReply:reply}:{draftReply:reply});
    const unconfirmed:ResponseInit[]=[
      {status:expectedStatus,headers:{'Content-Range':'bytes 0-10/512'}},
      {status:expectedStatus,headers:{'Content-Type':'text/plain'}},
      {status:expectedStatus,headers:{'Content-Type':'application/json; charset=utf-8, text/plain'}},
      {status:202},
      {status:206},
    ];
    for(const init of unconfirmed){
      const reply=Response.json(expectedDraft,init);
      const parse=reply.json.bind(reply);
      let readsOfBody=0;
      reply.json=async()=>{readsOfBody++;return parse();};
      const f=explore(reply);
      assert.deepEqual(await (created?f.create():f.submit('draft')),{kind:'stale',
        message:'The change could not be confirmed. Reload the exact announcement before trying again.'},JSON.stringify(init));
      assert.deepEqual(f.paths(),[...(created?reads.slice(0,-1):reads),expectedPath]);
      assert.deepEqual(f.calls.at(-1),{path:expectedPath,method:created?'POST':'PUT',query:created?{}:query,
        body:JSON.stringify({title:expectedDraft.title,body:expectedDraft.body,
          ...(created?{yearId:year,classId:schoolClass}:{expectedRevision:3})})});
      assert.deepEqual(f.revalidations,[]);
      assert.equal(readsOfBody,0);
      assert.equal(reply.bodyUsed,true);
    }
    const good=explore(Response.json(expectedDraft,{status:expectedStatus,headers:{'Content-Type':'Application/JSON; charset=utf-8'}}));
    const result=await (created?good.create():good.submit('draft'));
    assert.equal(result.kind,'success');
    assert.equal(result.id,created?id:undefined);
    assert.equal(good.calls.filter(({method})=>method!=='GET').length,1);
    assert.equal(good.revalidations.length,created?1:2);
  });
}

test('a conflicted publication or withdrawal readback keeps the exact notice and original class list page',async()=>{
  for(const [target,current] of [['PUBLISHED',item],['WITHDRAWN',published]] as const){
    const f=announcementFixture({realPublication:true,current,publicationReply:new Response(null,{status:409})});
    const original={...query,listAfter:anchor};
    assert.equal((await f.submit('publication',target)).kind,'stale');
    const html=await f.render({id,query:original});
    const recovery=announcementHref(html,'Check this announcement again');
    assert.deepEqual(recovery,{path:'/workspace/'+school+'/announcements/'+id,query:original});
    assert.doesNotMatch(html,/discards unsaved text/);
    const reopened=await f.render({id,query:recovery.query});
    assert.deepEqual(announcementHref(reopened,'Back to announcements for this audience').query,{...query,after:anchor});
    assert.deepEqual(f.calls.filter(({method})=>method==='PUT').map(({path})=>path),[itemApi+'/publication']);
    assert.equal(f.calls.filter(({path,method})=>path===itemApi&&method==='GET').length,3);
    for(const call of f.calls.filter(({path})=>path===itemApi||path===itemApi+'/publication'))
      assert.deepEqual(call.query,query,'The list cursor is navigation only.');
    assert.deepEqual(f.revalidations,[]);
  }
});

test('a created private draft and any unconfirmed save keep the same exact class announcements page',async()=>{
  const draft={...item,revision:0,title:'New draft',body:'New exact text'};
  for(const status of [201,202]){
    const f=announcementFixture({realCreation:true,current:draft,createReply:Response.json(draft,{status})});
    const current=announcementHref(await f.renderList(),'Next page');
    assert.deepEqual(current.query,{...query,after:anchor});
    assert.match(await f.renderList(current.query),/Create announcement draft/);
    assert.equal((await f.create()).kind,status===201?'success':'stale');
    const response=await f.renderList(current.query);
    if(status===201){
      const saved=announcementHref(response,'Open created announcement draft');
      assert.deepEqual(saved.query,{...query,listAfter:anchor});
      const exact=await f.render({id:saved.path.split('/').at(-1)!,query:saved.query});
      assert.match(exact,/New exact text/);
      assert.deepEqual(f.calls.at(-1),{path:itemApi,method:'GET',query,body:undefined});
      assert.deepEqual(announcementHref(exact,'Back to announcements for this audience'),current);
    }else{
      assert.doesNotMatch(response,/Open created announcement draft|Private draft saved/);
      assert.deepEqual(announcementHref(response,'Reload this announcement list (discards unsaved text)'),current);
      assert.deepEqual(f.revalidations,[]);
    }
    assert.deepEqual(f.calls.filter(({method})=>method!=='GET'),[{path:listApi,method:'POST',query:{},
      body:JSON.stringify({title:draft.title,body:draft.body,yearId:year,classId:schoolClass})}]);
  }
  const first=announcementFixture({realCreation:true,current:draft});
  await first.create();
  assert.deepEqual(announcementHref(await first.renderList(),'Open created announcement draft').query,query);
});

test('the exact staff notice shows the same recorded first publication before and after withdrawal, never a delivery time',async()=>{
  const first='2026-11-26T14:30:27.123456+05:30';
  const shown=/<time dateTime="2026-11-26T14:30:27\.123456\+05:30">2026-11-26 09:00:27 UTC<\/time>/i;
  const original={...published,publishedAt:first,revision:4};
  for(const [current,status,manage] of [
    [original,'Published in Eduverse',false],
    [{...original,state:'WITHDRAWN',revision:5},'Withdrawn permanently',true],
  ] as const){
    const f=announcementFixture({reply:Response.json(current,{headers:{'Cache-Control':'no-store'}}),manage});
    const html=await f.render({id,query:{...query,listAfter:anchor}});
    assert.match(html,new RegExp('<strong>Status:</strong> '+status));
    assert.match(html,/First published in Eduverse:/);
    assert.match(html,shown);
    assert.doesNotMatch(html,/withdrawn at|delivered at|sent at/i);
    assert.deepEqual(announcementHref(html,'Back to announcements for this audience').query,{...query,after:anchor});
    assert.deepEqual(f.calls.map(({method,path})=>[method,path]),reads.map(path=>['GET',path]));
  }
});

test('never-published, invalid and unauthorized announcement records do not show a first publication',async()=>{
  const draft=announcementFixture({reply:Response.json(item,{headers:{'Cache-Control':'no-store'}})});
  assert.doesNotMatch(await draft.render(),/First published in Eduverse|<time /);
  assert(draft.calls.every(({method})=>method==='GET'));
  const malformed=announcementFixture({reply:Response.json({...published,publishedAt:null},{headers:{'Cache-Control':'no-store'}})});
  await assert.rejects(malformed.render());
  const deniedRead=announcementFixture({manage:false,reply:Response.json({...published,state:'WITHDRAWN'},
    {headers:{'Cache-Control':'no-store'}})});
  await assert.rejects(deniedRead.render(),denied);
  assert([...malformed.calls,...deniedRead.calls].every(({method})=>method==='GET'));
});

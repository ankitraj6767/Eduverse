import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {compileFunction} from 'node:vm';
import {test} from 'node:test';
import {createElement,type ReactNode} from 'react';
import {renderToStaticMarkup} from 'react-dom/server';
import ts from 'typescript';
import * as contracts from '../lib/helpdesk-own-claim-release-contracts.ts';
import * as tickets from '../lib/helpdesk-own-claim-release-ticket.ts';
import * as staffContracts from '../lib/staff-helpdesk-contracts.ts';

const external=createRequire(import.meta.url),key=new Uint8Array(32).fill(19),token='fictional-helpdesk-manager';
const id=(n:number)=>'a132f05e-8f27-4018-8000-'+String(n).padStart(12,'0');
const scope=contracts.ownClaimScope.parse({school:id(1),ticket:id(2)});
const review={...scope,revision:7},context={ticketId:scope.ticket,reviewedRevision:7},receipt={...context,recordedOpenRevision:8};
const denied=new Error('Synthetic not found'),school={id:scope.school,displayName:'Synthetic school',permissions:['helpdesk.queue.read','helpdesk.queue.manage']};
function load(file:URL,deps:Record<string,unknown>){
  const {outputText,diagnostics}=ts.transpileModule(readFileSync(file,'utf8'),{fileName:file.pathname,reportDiagnostics:true,
    compilerOptions:{module:ts.ModuleKind.CommonJS,jsx:ts.JsxEmit.ReactJSX,target:ts.ScriptTarget.ES2022,esModuleInterop:true,ignoreDeprecations:'6.0'}});
  assert.deepEqual(diagnostics,[]);
  const module={exports:{}};
  compileFunction(outputText,['require','module','exports'],{filename:file.pathname})((name:string)=>{
    if(name in deps)return deps[name];
    if(!name.startsWith('.'))return external(name);
    assert.fail('Uninstrumented relative module: '+name);
  },module,module.exports);
  return module.exports;
}
function fixture(){
  const calls:string[]=[];
  let allowed=true,changed=false,denyAfterRead=false,history=false;
  const lib='../../../../../../../lib/';
  const Page=(load(new URL('../app/workspace/[schoolId]/helpdesk/queue/[ticketId]/release-own-claim/page.tsx',import.meta.url),{
    'next/navigation':{notFound:()=>{throw denied;},redirect:()=>{throw denied;}},
    [lib+'academic-view']:{academicView:(p:Promise<unknown>)=>p},
    [lib+'auth']:{sessionToken:async()=>token,key:()=>key},
    [lib+'staff-helpdesk-contracts']:staffContracts,
    [lib+'helpdesk-own-claim-release-contracts']:contracts,
    [lib+'helpdesk-own-claim-release-ticket']:tickets,
    [lib+'helpdesk-own-claim-release-api']:{
      currentOwnClaimManager:async(_t:string,s:contracts.OwnClaimScope)=>{calls.push('manager');assert.deepEqual(s,scope);return allowed?school:null;},
      readExactOwnClaimReview:async(_t:string,r:contracts.OwnClaimReview)=>{calls.push('review');assert.deepEqual(r,review);
        if(denyAfterRead)allowed=false;if(changed)throw Error('Exact own claim changed');return context;},
      readRecordedOwnClaimRelease:async(_t:string,r:contracts.OwnClaimReview)=>{calls.push('receipt');assert.deepEqual(r,review);
        if(denyAfterRead)allowed=false;return history?receipt:null;}
    },
    '../../../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>children},
    '../../../../my-report-cards/print-controls':{RevalidatePrivatePage:()=>null},
    './form':{OwnClaimReleaseForm:({checkHref}:{checkHref:string})=>createElement('form',{'aria-label':'Confirm release of my exact helpdesk claim'},
      createElement('a',{href:checkHref},'Check exact recorded release'))}
  }) as typeof import('../app/workspace/[schoolId]/helpdesk/queue/[ticketId]/release-own-claim/page')).default;
  return {calls,changed:()=>{changed=true;},revoke:()=>{denyAfterRead=true;},record:()=>{history=true;},
    render:async(q:Record<string,string>)=>renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:scope.school,ticketId:scope.ticket}),
      searchParams:Promise.resolve(q)}))};
}
function checkLink(html:string){
  const raw=html.match(/href="([^"]+)"[^>]*>Check exact recorded release<\/a>/)?.[1];assert.ok(raw);
  return new URL(raw.replaceAll('&amp;','&'),'https://test.invalid');
}
test('new exact own claim review requires current authority and historical check never invokes review or submits',async()=>{
  const f=fixture(),html=await f.render({revision:'7'});
  assert.match(html,/In progress, assigned to you. Revision 7/);
  assert.match(html,/Confirm release of my exact helpdesk claim/);
  assert.deepEqual(f.calls.splice(0),['manager','review','manager']);
  const url=checkLink(html);assert.equal(url.searchParams.get('check'),'1');
  const unknown=await f.render(Object.fromEntries(url.searchParams));
  assert.match(unknown,/could not be verified/);assert.doesNotMatch(unknown,/<form|still open or who/);
  assert.deepEqual(f.calls.splice(0),['manager','receipt','manager']);
  f.record();
  const historical=await f.render(Object.fromEntries(url.searchParams));
  assert.match(historical,/verified at revision 8/);
  assert.match(historical,/does not establish that the ticket is still open/);
  assert.doesNotMatch(historical,/<form/);assert.deepEqual(f.calls.splice(0),['manager','receipt','manager']);
});
test('changed current own review or authority loss never offers confirmation',async()=>{
  const f=fixture();f.changed();
  const html=await f.render({revision:'7'});
  assert.match(html,/No confirmation is available/);assert.doesNotMatch(html,/<form/);
  const lost=fixture();lost.revoke();
  await assert.rejects(lost.render({revision:'7'}),denied);
  assert.deepEqual(lost.calls,['manager','review','manager']);
});
async function detail(assignedToMe:boolean,canManage:boolean,state:'IN_PROGRESS'|'OPEN'='IN_PROGRESS'){
  const lib='../../../../../../lib/';
  const row={id:scope.ticket,categoryId:id(4),categoryLabel:'Synthetic category',title:'Synthetic ticket',body:'Synthetic message',
    resolution:null,state,revision:7,assignedToMe,createdAt:'2026-12-01T09:00:00Z',closedAt:null};
  const Page=(load(new URL('../app/workspace/[schoolId]/helpdesk/queue/[ticketId]/page.tsx',import.meta.url),{
    'next/navigation':{notFound:()=>{throw denied;}},
    [lib+'academic-view']:{academicView:(p:Promise<unknown>)=>p},
    [lib+'api']:{ApiError:class extends Error{}},
    [lib+'auth']:{key:()=>key},
    [lib+'helpdesk-orphan-recovery-api']:{getExactHelpdeskRecovery:()=>assert.fail('No orphan permission')},
    [lib+'helpdesk-orphan-recovery-contracts']:{canReadHelpdeskRecovery:()=>false},
    [lib+'helpdesk-orphan-recovery-ticket']:{sealHelpdeskRecovery:()=>assert.fail('No orphan controls')},
    [lib+'staff-helpdesk-api']:{exactStaffHelpdeskTicket:async()=>row},
    [lib+'staff-helpdesk-contracts']:staffContracts,
    [lib+'staff-helpdesk-messages-contracts']:{staffNotePath:()=>'/fixture-notes'},
    '../../../homework/frame':{HomeworkFrame:({children}:{children:ReactNode})=>children},
    '../../../homework/homework.module.css':{},
    '../../access':{staffHelpdeskAccess:async()=>({school,token,grants:{canRead:true,canManage,canConfigure:false}})},
    '../../forms':{HelpdeskActionForm:()=>null}
  }) as typeof import('../app/workspace/[schoolId]/helpdesk/queue/[ticketId]/page')).default;
  return renderToStaticMarkup(await Page({params:Promise.resolve({schoolId:scope.school,ticketId:scope.ticket})}));
}
test('existing exact ticket offers release route only for assigned current manager in progress',async()=>{
  const own=await detail(true,true);
  assert.match(own,/release-own-claim\?revision=7/);assert.match(own,/Review release of my claim/);
  for(const [assigned,manage,state] of [[false,true,'IN_PROGRESS'],[true,false,'IN_PROGRESS'],[false,true,'OPEN']] as const)
    assert.doesNotMatch(await detail(assigned,manage,state),/Review release of my claim|release-own-claim/);
});

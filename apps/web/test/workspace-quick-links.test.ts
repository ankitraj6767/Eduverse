import assert from 'node:assert/strict';
import {randomBytes} from 'node:crypto';
import test from 'node:test';
import {effectiveQuickLinkHrefs,matchesQuickLinkSave,quickLinkCode,quickLinkConfiguration,quickLinkConfigPath,quickLinkInput,visibleQuickLinks,
  WORKSPACE_QUICK_LINKS_CONFIGURE,WORKSPACE_QUICK_LINKS_READ} from '../lib/workspace-quick-links-contracts.ts';
import {openQuickLinkReview,sealQuickLinkReview} from '../lib/workspace-quick-links-ticket.ts';

const school='f88a0000-0000-4000-8000-000000000001',another='f88a0000-0000-4000-8000-000000000002';
const root='/workspace/'+school;
const all=quickLinkCode.options;

test('only four exact staff code paths, no arbitrary paths, IDs, URLs, duplicates or extra fields',()=>{
  for(const invalid of [{links:['//evil.example']},{links:['/my-exams']},{links:['STUDENT_HOME']},{links:[all[0],all[0]]},
    {links:all,url:'https://example.test'},{links:[...all,all[0]]}])assert.equal(visibleQuickLinks.safeParse(invalid).success,false);
  assert.equal(quickLinkInput.safeParse({expectedRevision:1,links:all,href:'/elsewhere'}).success,false);
  assert.deepEqual(effectiveQuickLinkHrefs(school,all,[WORKSPACE_QUICK_LINKS_READ,'academics.read','calendar.manage','exams.read'])
    .map(({href})=>href),['/academics','/curriculum','/exams','/calendar-events'].map((path)=>root+path));
  assert.deepEqual(effectiveQuickLinkHrefs(school,[...all].reverse(),[WORKSPACE_QUICK_LINKS_READ,'academics.manage','exams.manage'])
    .map(({href})=>href),[root+'/exams',root+'/academics']);
});

test('configure never implies pin visibility and independent native gates do not widen',()=>{
  assert.deepEqual(effectiveQuickLinkHrefs(school,all,[WORKSPACE_QUICK_LINKS_CONFIGURE,'academics.read','calendar.read']),[]);
  assert.deepEqual(effectiveQuickLinkHrefs(school,all,[WORKSPACE_QUICK_LINKS_READ]),[]);
  assert.deepEqual(effectiveQuickLinkHrefs(school,all,[WORKSPACE_QUICK_LINKS_READ,'academics.manage']).map(({code})=>code),['ACADEMIC_SETUP']);
});

test('no-op acknowledgment must keep revision; changed reviewed order must advance once',()=>{
  const before=quickLinkConfiguration.parse({revision:2,links:['ACADEMIC_SETUP','CURRICULUM']});
  const noop=quickLinkInput.parse({expectedRevision:2,links:before.links});
  const reordered=quickLinkInput.parse({expectedRevision:2,links:[...before.links].reverse()});
  assert.equal(matchesQuickLinkSave(before,noop,before),true);
  assert.equal(matchesQuickLinkSave(before,noop,{...before,revision:3}),false);
  assert.equal(matchesQuickLinkSave(before,reordered,{revision:3,links:reordered.links}),true);
  assert.equal(matchesQuickLinkSave(before,reordered,before),false);
  assert.equal(matchesQuickLinkSave(before,{...noop,expectedRevision:1},before),false);
  assert.equal(quickLinkInput.safeParse({expectedRevision:Number.MAX_SAFE_INTEGER,links:[]}).success,false);
  assert.equal(matchesQuickLinkSave({revision:0,links:[]},{expectedRevision:0,links:[]},{revision:0,links:[]}),true);
});

test('review ticket binds exact school, actor and prior revision',async()=>{
  const key=randomBytes(32);
  const review={school,expectedRevision:9};
  assert.equal(quickLinkConfigPath(school),root+'/workspace-quick-links');
  const packet=await sealQuickLinkReview(key,'synthetic-a',review);
  assert.deepEqual(await openQuickLinkReview(key,'synthetic-a',school,packet),review);
  assert.equal(await openQuickLinkReview(key,'synthetic-a',another,packet),null);
  assert.equal(await openQuickLinkReview(key,'synthetic-b',school,packet),null);
  assert.equal(await openQuickLinkReview(key,'synthetic-a',school,packet+'bad'),null);
});

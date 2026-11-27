import assert from 'node:assert/strict';
import test from 'node:test';
import {HOMEPAGE_DRAFT,HOMEPAGE_PUBLISH,canHomepageManage,homepageCmsGrants,homepageCmsWorkspace,homepageDraftUpdate,
  homepagePublicationUpdate,sameHomepageBlocks} from '../lib/homepage-cms-contracts.ts';
import {schoolHomepageBlocks} from '../lib/school-homepage-contracts.ts';

const id='d8eb1b4a-cc0c-4553-996c-e9828985c14f',old='f33be81e-3294-469d-b49f-098751745c9e';
const blocks=schoolHomepageBlocks.parse([
  {kind:'ABOUT',heading:'About our school',body:'We learn together.'},
  {kind:'FAQ',heading:'Questions',entries:[{question:'When is school?',answer:'On school days.'},{question:'What can we study?',answer:'Many subjects.'}]},
]);
const workspace={revision:3,draft:{id,blocks},published:{id:old,blocks:blocks.slice(0,1)},canDraft:true,canPublish:true,canWithdraw:true};
test('draft and exact pointer controls use separate user grants and authoritative action flags',()=>{
  const authoritative=homepageCmsWorkspace.parse(workspace);
  assert.equal(canHomepageManage(['school.brand']),false);
  assert.deepEqual(homepageCmsGrants([HOMEPAGE_DRAFT],authoritative),{canDraft:true,canPublish:false,canWithdraw:false});
  assert.deepEqual(homepageCmsGrants([HOMEPAGE_PUBLISH],authoritative),{canDraft:false,canPublish:true,canWithdraw:true});
  assert.equal(homepageCmsGrants([HOMEPAGE_PUBLISH],{...authoritative,canPublish:false}).canPublish,false);
  assert.equal(homepagePublicationUpdate.safeParse({snapshotId:id,expectedRevision:Number.MAX_SAFE_INTEGER}).success,false);
  assert.equal(homepagePublicationUpdate.safeParse({snapshotId:id,expectedRevision:3}).success,true);
});
test('invalid publication snapshots fail closed and private fields never become CMS projections',()=>{
  const parsed=homepageCmsWorkspace.parse({...workspace,author:'private',draft:{...workspace.draft,actor:'private'}});
  assert.equal('author' in parsed,false);
  assert.equal('actor' in parsed.draft!,false);
  assert.equal(homepageCmsWorkspace.safeParse({...workspace,revision:0}).success,false);
  assert.equal(homepageCmsWorkspace.safeParse({...workspace,published:{id,blocks},canPublish:true}).success,false);
  assert.equal(homepageCmsWorkspace.safeParse({...workspace,published:{id,blocks:blocks.slice(0,1)},canPublish:false}).success,false);
  assert.equal(homepageCmsWorkspace.safeParse({...workspace,draft:{id,blocks:[]}}).success,false);
  assert.equal(homepageCmsWorkspace.safeParse({...workspace,draft:{id,blocks:[]},canPublish:false}).success,true);
});
test('private draft preserves typed block and FAQ order and permits an explicitly empty draft only',()=>{
  assert.equal(homepageDraftUpdate.safeParse({blocks:[],expectedRevision:3}).success,true);
  assert.equal(sameHomepageBlocks(blocks,[...blocks].reverse()),false);
  const faq=blocks.find(block=>block.kind==='FAQ')!;
  if(faq.kind!=='FAQ')throw Error('expected FAQ');
  assert.equal(sameHomepageBlocks(blocks,[blocks[0],{...faq,entries:[...faq.entries].reverse()}]),false);
  for(const body of ['<i>text</i>','https://example.org','office@example.org','Text\nNew line']){
    assert.equal(homepageDraftUpdate.safeParse({blocks:[{kind:'ABOUT',heading:'About',body}],expectedRevision:3}).success,false);
  }
});

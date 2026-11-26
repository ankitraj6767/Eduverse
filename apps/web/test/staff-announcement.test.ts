import assert from 'node:assert/strict';
import {test} from 'node:test';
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

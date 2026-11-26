import assert from 'node:assert/strict';
import {test} from 'node:test';
import {allowedLearningTransition,appendLearningInput,classLearningHref,createLearningInput,editLearningDraftInput,learningDetailSchema,
  learningOptionsSchema,learningPickerQuery,publishLearningInput} from '../lib/learning-staff-contracts.ts';
const schoolId='836fe27e-a88d-4222-9ecf-fa8e8f5a450d',yearId='67535cbf-1883-4b7d-b298-0a4a7286624b',classId='f4201db5-1766-4504-8348-93dfd8349f56';
const courseId='1bfcfcea-870d-4989-a071-c85d17f2d0f5';
const course={id:courseId,subjectId:yearId,subjectLabel:'Science',title:'Fictional course',summary:'Two\nlines',state:'DRAFT' as const,revision:1};
const lesson={id:schoolId,position:1,title:'Read',body:'<em>Plain</em>\nSecond line'};

test('ordered exact class routes, revisions and lesson projection fail closed',()=>{
  assert.equal(learningPickerQuery.safeParse({class:classId}).success,false);
  assert.equal(learningPickerQuery.safeParse({year:yearId,after:courseId}).success,false);
  assert.equal(learningPickerQuery.safeParse({year:yearId,class:[classId]}).success,false);
  assert.equal(classLearningHref({schoolId,yearId,classId},undefined,courseId),
    '/workspace/'+schoolId+'/learning-courses/'+courseId+'?year='+yearId+'&class='+classId);
  assert.equal(learningDetailSchema.safeParse({course,lessons:[{...lesson,position:2}]}).success,false);
  assert.equal(learningDetailSchema.safeParse({course,lessons:[lesson,{...lesson,position:2}]}).success,false);
  assert.deepEqual(learningDetailSchema.parse({course:{...course,recordId:'omit'},lessons:[lesson]}),{course,lessons:[lesson]});
});
test('plain text authoring preserves line breaks and rejects invalid controls or oversized inputs',()=>{
  assert.equal(createLearningInput.parse({subjectId:yearId,title:' Test ',summary:'One\nTwo'}).title,'Test');
  assert.equal(appendLearningInput.parse({title:lesson.title,body:lesson.body,expectedRevision:'0'}).body,lesson.body);
  assert.equal(appendLearningInput.safeParse({title:'Bad',body:'Ab\u0001cd',expectedRevision:'0'}).success,false);
  assert.equal(appendLearningInput.safeParse({title:'Long',body:'x'.repeat(18001),expectedRevision:'0'}).success,false);
  for(const rev of ['01','-1','9007199254740991','1.5'])
    assert.equal(publishLearningInput.safeParse({state:'PUBLISHED',expectedRevision:rev}).success,false);
});
test('empty drafts cannot publish, published courses only archive, and archived editions cannot change',()=>{
  assert.equal(allowedLearningTransition({course,lessons:[]}),null);
  assert.equal(allowedLearningTransition({course,lessons:[lesson]}),'PUBLISHED');
  assert.equal(allowedLearningTransition({course:{...course,state:'PUBLISHED'},lessons:[lesson]}),'ARCHIVED');
  assert.equal(allowedLearningTransition({course:{...course,state:'ARCHIVED'},lessons:[lesson]}),null);
  assert.equal(publishLearningInput.safeParse({state:'DRAFT',expectedRevision:'2'}).success,false);
});
test('exact verified class labels required; subject IDs cannot be repeated',()=>{
  const options={canManage:true,classLabel:'Class',section:'A',yearLabel:'Year',subjects:[{id:schoolId,code:'SCI',label:'Science'}]};
  assert(learningOptionsSchema.safeParse(options).success);
  assert.equal(learningOptionsSchema.safeParse({...options,classLabel:null}).success,false);
  assert.equal(learningOptionsSchema.safeParse({...options,subjects:[...options.subjects,...options.subjects]}).success,false);
});

test('draft metadata edits only change plain title and summary at an exact revision',()=>{
  const edit={title:' Revised course ',summary:'Text <b>not markup</b>\nNext line',expectedRevision:'3'};
  assert.deepEqual(editLearningDraftInput.parse(edit),{title:'Revised course',summary:edit.summary,expectedRevision:3});
  for(const extra of [{state:'PUBLISHED'},{subjectId:courseId},{position:2},{classId}])
    assert.equal(editLearningDraftInput.safeParse({...edit,...extra}).success,false);
  assert.equal(editLearningDraftInput.safeParse({...edit,expectedRevision:'9007199254740991'}).success,false);
  assert.equal(appendLearningInput.safeParse({title:'Lesson',body:'New text',expectedRevision:'3',position:2}).success,false);
});

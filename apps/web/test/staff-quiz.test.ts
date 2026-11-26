import assert from 'node:assert/strict';
import {test} from 'node:test';
import {canAppendQuiz,canPublishQuiz,quizCourseContext,newStaffQuizQuestion,staffQuizPaper,staffQuizPath,staffQuizExactFilter}
  from '../lib/staff-quiz-contracts.ts';
const schoolId='042541f0-fe3a-4733-ace7-4d5e5250202a',yearId='22ae9cbb-1cee-4ef1-9240-0f758cf19753',
  classId='0bb3d1a8-e11d-4eb1-803d-4139f9945562',courseId='ca72df99-0bfb-47b9-8884-59f3de37bb50',quizId='f5c7441b-0c20-48f1-b5b0-259c893b90fc',
  questionId='ac062932-02b9-4fac-91e1-8f8f0097cdd9';
const input={prompt:'  Fictional question? ',choices:['First',' Second ','Third'],correctIndex:'1',expectedRevision:'2'};
const question={position:1,id:questionId,prompt:'Fictional question?',choices:['First','Second','Third'],correctIndex:1};
const quiz={id:quizId,title:'Synthetic quiz',state:'DRAFT' as const,revision:2};
test('single-line question input requires ordered distinct choices and an exact zero-based correct choice',()=>{
  assert.deepEqual(newStaffQuizQuestion.parse(input),{prompt:'Fictional question?',choices:['First','Second','Third'],correctIndex:1,expectedRevision:2});
  for(const bad of [{choices:['First',' first ']},{choices:['Only']},{correctIndex:'3'},{correctIndex:''},{correctIndex:'01'},
    {expectedRevision:'0.1'},{prompt:'bad\u0000record'},{prompt:'Two\nlines'},{choices:['1','2','3','4','5','6','7']}])
    assert(!newStaffQuizQuestion.safeParse({...input,...bad}).success);
});
test('staff paper order and publication freeze are exact; empty drafts cannot publish',()=>{
  const empty=staffQuizPaper.parse({quiz,questions:[]});
  assert(canAppendQuiz(empty));
  assert(!canPublishQuiz(empty));
  const paper=staffQuizPaper.parse({quiz,questions:[question]});
  assert(canPublishQuiz(paper));
  assert(!staffQuizPaper.safeParse({quiz,questions:[{...question,position:2}]}).success);
  assert(!staffQuizPaper.safeParse({quiz,questions:[question,{...question,position:2}]}).success);
  assert(!staffQuizPaper.safeParse({quiz,questions:[{...question,correctIndex:3}]}).success);
  const published=staffQuizPaper.parse({quiz:{...quiz,state:'PUBLISHED'},questions:[question]});
  assert(!canAppendQuiz(published));
  assert(!canPublishQuiz(published));
});
test('quiz navigation keeps class and course context and capability has no question projection',()=>{
  const scope={schoolId,yearId,classId,courseId};
  assert.equal(staffQuizPath(scope,quizId),'/workspace/'+schoolId+'/learning-courses/'+courseId+'/quizzes/'+quizId+'?year='+yearId+'&class='+classId);
  assert.throws(()=>staffQuizPath(scope,quizId,questionId));
  assert(!staffQuizExactFilter.safeParse({year:yearId,class:[classId,yearId]}).success);
  const context={courseTitle:'Synthetic course',courseState:'DRAFT',classLabel:'Fictional class',section:'A',yearLabel:'Synthetic year'};
  assert(quizCourseContext.safeParse(context).success);
  assert(!quizCourseContext.safeParse({...context,questions:[question]}).success);
});

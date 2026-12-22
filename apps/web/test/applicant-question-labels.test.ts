import assert from 'node:assert/strict';
import {test} from 'node:test';
import {applicantQuestionLabels} from '../lib/applicant-question-labels.ts';

test('applicant label presentation keeps distinct order, wording and required flags',()=>{
  assert.deepEqual(applicantQuestionLabels([]),[]);
  assert.deepEqual(applicantQuestionLabels([
    {label:'Cycle',required:false},{label:'Programme',required:true},
  ]),['Cycle','Programme (required)']);
});
test('applicant label presentation numbers the complete set only for articulated duplicate labels',()=>{
  assert.deepEqual(applicantQuestionLabels([
    {label:'Cycle',required:true},{label:'CYCLE',required:false},{label:'Optional',required:false},
  ]),['Question 1: Cycle (required)','Question 2: CYCLE','Question 3: Optional']);
  assert.deepEqual(applicantQuestionLabels([
    {label:'Cycle',required:true},{label:'Cycle (required)',required:false},
  ]),['Question 1: Cycle (required)','Question 2: Cycle (required)']);
});

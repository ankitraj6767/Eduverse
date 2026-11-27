import assert from 'node:assert/strict';
import test from 'node:test';
import {canManageSubjectGroups,canReadSubjectGroups,projectOrderedSubjects,sameReviewedCatalogSubjects,sameSubjectGroup,
  subjectGroupCode,subjectGroupCodeInput,subjectGroupDetail,subjectGroupEdit,subjectGroupLabel,subjectGroupPath,subjectGroupRetire}
  from '../lib/subject-group-contracts.ts';

const school='cadb2eeb-4663-4f44-9d25-af497e1ffbf5',year='298a166e-ce4c-49e6-8cfc-68bb545ee94d',
  science='086b3fc8-1ff2-4e70-9d98-f5b1c2d2dc4b',art='4233086d-3d80-41b2-a7c8-15973149ff70',
  foreign='ff1c920e-d5ed-4cdd-b531-f3e0737e942b';
const catalog=[{id:science,code:'SCIENCE',label:'Fictional science'},{id:art,code:'ART',label:'Fictional art'}];
const group=subjectGroupDetail.parse({code:'ACTIVE_1',label:'Science and design',state:'ACTIVE',revision:1,subjects:catalog});
test('existing academic authorization and independent group authorities are both required',()=>{
  const read=['academics.read','subject_groups.read'];
  assert.equal(canReadSubjectGroups(read),true);
  assert.equal(canReadSubjectGroups(['academics.read','academics.manage','subject_groups.manage']),false);
  assert.equal(canManageSubjectGroups(read),false);
  assert.equal(canManageSubjectGroups([...read,'subject_groups.manage']),false);
  assert.equal(canManageSubjectGroups([...read,'academics.manage','subject_groups.manage']),true);
});
test('canonical codes, NFC bounded labels and strict unique ordered selections',()=>{
  assert.equal(subjectGroupCodeInput.parse('science_1'),'SCIENCE_1');
  assert.equal(subjectGroupCode.safeParse('science').success,false);
  assert.equal(subjectGroupCode.safeParse('../science').success,false);
  assert.equal(subjectGroupLabel.parse(' Cafe\u0301 (+Art) '),'Café (+Art)');
  for(const label of ['<html>','www.fake.test','more\nlines','../group','A'.repeat(81)]){
    assert.equal(subjectGroupLabel.safeParse(label).success,false);
  }
  const input={expectedRevision:0,label:'Fictional group',subjectIds:[art,science]};
  assert.deepEqual(subjectGroupEdit.parse(input).subjectIds,[art,science]);
  assert.equal(subjectGroupEdit.safeParse({...input,subjectIds:[art,art.toUpperCase()]}).success,false);
  assert.equal(subjectGroupEdit.safeParse({...input,subjectIds:[]}).success,false);
  assert.equal(subjectGroupEdit.safeParse({...input,roster:[]}).success,false);
  assert.equal(subjectGroupRetire.safeParse({expectedRevision:0}).success,false);
});
test('same-year review keeps ordered labels and exact current revision; groups do not carry other records',()=>{
  assert.deepEqual(projectOrderedSubjects(catalog,[art,science]),[catalog[1],catalog[0]]);
  assert.equal(projectOrderedSubjects(catalog,[art,foreign]),null);
  assert.equal(sameReviewedCatalogSubjects(catalog,[{...catalog[0],label:'Changed name'},catalog[1]]),false);
  assert.equal(sameSubjectGroup(group,{...group,subjects:[...catalog].reverse()}),false);
  assert.equal(sameSubjectGroup(group,{...group,state:'RETIRED',revision:2}),false);
  assert.equal(subjectGroupDetail.safeParse({...group,subjects:[{...catalog[0],teacher:'not allowed'}]}).success,false);
  assert.match(subjectGroupPath(school,year,'ACTIVE_1'),new RegExp('/subject-groups/'+year+'/ACTIVE_1$'));
});

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { publicSchoolHomepage, schoolHomepageBlocks } from '../lib/school-homepage-contracts.ts';

const about={kind:'ABOUT',heading:'  Our school  ',body:'We learn **through practice** & discussion.'};
const admissions={kind:'ADMISSIONS',heading:'Admissions',body:'We welcome applications.'};
const faq={kind:'FAQ',heading:'Questions',entries:[{question:'¿Cuándo podemos visitar?',answer:'Solicite una cita.'}]};

test('exact public block vocabulary preserves display order and allows no published content',()=>{
  const value=publicSchoolHomepage.parse({slug:'example-school',blocks:[faq,about,admissions]});
  assert.deepEqual(value.blocks.map(({kind})=>kind),['FAQ','ABOUT','ADMISSIONS']);
  assert.deepEqual(value.blocks[1],{...about,heading:'Our school'});
  assert.deepEqual(value.blocks[0],faq);
  assert.deepEqual(publicSchoolHomepage.parse({slug:'example-school',blocks:[]}).blocks,[]);
});

test('strict projection rejects extra, duplicate or malformed blocks instead of exposing them',()=>{
  for(const blocks of [
    [about,about], [{...about,kind:'HERO'}], [{...about,ctaUrl:'/elsewhere'}], [{...admissions,formId:'private'}],
    [{...faq,entries:[]}], [{...faq,entries:Array(7).fill(faq.entries[0])}],
    [{...faq,entries:[{...faq.entries[0],author:'private'}]}], [{...about,heading:'x'.repeat(101)}],
    [{...about,body:'x'.repeat(601)}], [{...about,body:' '}],
  ]) assert.equal(schoolHomepageBlocks.safeParse(blocks).success,false);
  assert.equal(publicSchoolHomepage.safeParse({slug:'example-school',blocks:[about],schoolId:'private'}).success,false);
  assert.equal(publicSchoolHomepage.safeParse({slug:'other-school/../example-school',blocks:[about]}).success,false);
});

test('blocks reject controls and link forms without changing ordinary multilingual text',()=>{
  for(const body of ['Hello\nworld','Review\u202e now','Give <b>more</b>', 'Go to example.edu','//elsewhere',
    'javascript:alert', 'news://provider','hello@school.example','Visit www.example.edu', 'https:elsewhere',
  ]) assert.equal(schoolHomepageBlocks.safeParse([{...about,body}]).success,false,body);
  const body='संस्कृत एवं विद्यालय · Français **confiance**';
  assert.equal(schoolHomepageBlocks.safeParse([{...about,body}]).success,true);
});

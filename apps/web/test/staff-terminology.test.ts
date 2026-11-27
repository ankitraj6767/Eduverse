import assert from 'node:assert/strict';
import test from 'node:test';
import {canConfigureStaffTerminology,canUseStaffTerminology,DEFAULT_STAFF_TERMINOLOGY,effectiveAcademicTerminology,sameStaffTerminologyReview,
  STAFF_TERMINOLOGY_CONFIGURE,STAFF_TERMINOLOGY_READ,staffTerminologyConfig,staffTerminologyView,terminologyPreview} from '../lib/staff-terminology-contracts.ts';

const profile={classTerm:'YEAR_GROUP',sectionTerm:'DIVISION'} as const;
const en=staffTerminologyView.parse({revision:1,schoolLocale:'en-IN',appliesToLocale:true,profile,labels:terminologyPreview(profile,true)});
const hi=staffTerminologyView.parse({revision:1,schoolLocale:'hi-IN',appliesToLocale:false,profile,labels:DEFAULT_STAFF_TERMINOLOGY});
test('read and configure grants do not follow from Academics or branding',()=>{
  assert.equal(canUseStaffTerminology(['academics.read','school.brand']),false);
  assert.equal(canUseStaffTerminology([STAFF_TERMINOLOGY_READ]),true);
  assert.equal(canConfigureStaffTerminology([STAFF_TERMINOLOGY_READ]),false);
  assert.equal(canUseStaffTerminology([STAFF_TERMINOLOGY_CONFIGURE]),true);
  assert.equal(canConfigureStaffTerminology([STAFF_TERMINOLOGY_CONFIGURE]),true);
});
test('only exact built-in term pairs can be displayed and locale fallback does not translate',()=>{
  assert.deepEqual(effectiveAcademicTerminology(null),DEFAULT_STAFF_TERMINOLOGY);
  assert.deepEqual(effectiveAcademicTerminology(hi),DEFAULT_STAFF_TERMINOLOGY);
  assert.deepEqual(hi.profile,profile);
  assert.deepEqual(effectiveAcademicTerminology(en),{classSingular:'Year group',classPlural:'Year groups',sectionSingular:'Division',sectionPlural:'Divisions'});
  assert.equal(staffTerminologyView.safeParse({...en,labels:{...en.labels,classPlural:'Classes'}}).success,false);
  assert.equal(staffTerminologyView.safeParse({...hi,labels:en.labels}).success,false);
  assert.equal(staffTerminologyView.safeParse({...hi,appliesToLocale:true}).success,false);
  assert.equal(staffTerminologyView.safeParse({...en,revision:0}).success,false);
});
test('configuration requires exact unchanged locale, a safe revision and only approved keys',()=>{
  const config={...profile,expectedRevision:1,expectedSchoolLocale:'en-IN'};
  assert.equal(staffTerminologyConfig.safeParse(config).success,true);
  assert.equal(staffTerminologyConfig.safeParse({...config,expectedRevision:Number.MAX_SAFE_INTEGER}).success,false);
  assert.equal(staffTerminologyConfig.safeParse({...config,expectedRevision:'1'}).success,false);
  assert.equal(staffTerminologyConfig.safeParse({...config,classTerm:'Custom class'}).success,false);
  assert.equal(staffTerminologyConfig.safeParse({...config,publicEnabled:true}).success,false);
  assert.equal(staffTerminologyConfig.safeParse({...config,expectedSchoolLocale:' en-IN '}).success,false);
  assert.equal(sameStaffTerminologyReview(en,hi),false);
  assert.equal(sameStaffTerminologyReview(en,{...en,revision:2}),false);
});

import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1';
const cedar='ab100000-0000-4000-8000-000000000001';
const form=(key,slug='cedar-school')=>'/public/schools/'+slug+'/admission-forms/'+key;
const legacy=(key,slug)=>form(key,slug)+'/my-application';
const verified=(key,slug)=>legacy(key,slug)+'/verified-status';
const id=(part,n)=>'ad960000-0000-4000-800'+part+'-'+String(n).padStart(12,'0');
const closed='closed-application',unverified='unverified-application',willow='willow-school',inactive='inactive-status-school';
const utc=(day,time)=>'2025-02-'+String(day).padStart(2,'0')+'T'+time+':00.000Z';
const applicant=(outcome,instant)=>({outcome,instant});
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;
const timestamp=/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,9})?(?:Z|[+-]\d{2}:\d{2})$/;

test('signed exact verified status shows only the original applicant outcome and submission time', {timeout:75_000}, async()=>{
  const fixture=process.env.EDUVERSE_SMOKE_VERIFIED_APPLICANT_STATUS_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed verified applicant status fixture first.');
  const {tokens}=JSON.parse(await readFile(fixture,'ascii'));
  const slots={staff:'registrar',unverifiedOwner:'reviewer',willowOwner:'publisher',owner:'guardian',secondOwner:'student'};
  function token(actor){
    const raw=tokens?.[slots[actor]];
    if(typeof raw!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw))throw new Error('Missing synthetic bearer for '+actor);
    return raw;
  }
  const claims=Object.keys(slots).map(actor=>JSON.parse(Buffer.from(token(actor).split('.')[1],'base64url')));
  const subjects=claims.map(claim=>claim.sub);
  assert.equal(new Set(subjects).size,5,'distinct synthetic Keycloak signer subjects');
  assert.ok(subjects.every(value=>uuid.test(value)));
  assert.deepEqual(claims.map(claim=>claim.email_verified),[true,false,true,true,true]);
  assert.ok(claims.every(claim=>typeof claim.email==='string'&&claim.email.endsWith('@example.test')));
  const fixtureIds=[...Array.from({length:8},(_,i)=>id(2,i+1)),...Array.from({length:8},(_,i)=>id(3,i+1)),
    id(1,1),id(1,2),id(1,3),id(4,1)];
  const privateMarkers=[...subjects,...claims.map(claim=>claim.email),...fixtureIds,
    'QA-REF-STATUS','QA Private Workflow','QA Private Form','QA Private Answer','QA Private Applicant','qa-inert-status',
    'applicantSubject','caseId','formId','stageKey','pipelineId','answers','reference','revision','email_verified'];

  async function req(actor,path,expected,{method='GET',body}={}){
    const headers=new Headers();
    if(actor)headers.set('Authorization','Bearer '+token(actor));
    if(body!==undefined)headers.set('Content-Type','application/json');
    const reply=await fetch(api+path,{method,headers,body:body!==undefined?JSON.stringify(body):undefined,
      redirect:'error',signal:AbortSignal.timeout(8_000)});
    const isStatus=path.endsWith('/verified-status');
    const summary=(actor??'anonymous')+' '+method+' '+(isStatus?'exact verified status':'existing scoped route');
    assert.ok((Array.isArray(expected)?expected:[expected]).includes(reply.status),summary+': unexpected status '+reply.status);
    const text=await reply.text();
    if(isStatus){
      assert.ok(!privateMarkers.some(marker=>text.includes(marker)),summary+': private identity, workflow or form data leaked');
      if(reply.status===200){
        assert.ok(reply.headers.get('cache-control')?.split(',').some(value=>value.trim().toLowerCase()==='no-store'),summary+': cache');
        const row=JSON.parse(text);
        assert.deepEqual(Object.keys(row).sort(),['outcome','submittedAt'],summary+': exact two-field projection');
        assert.ok(typeof row.submittedAt==='string'&&timestamp.test(row.submittedAt),summary+': offset timestamp');
        assert.ok(['OPEN','ADMITTED','REJECTED','WITHDRAWN'].includes(row.outcome),summary+': closed outcome');
        return row;
      }
    }
    return reply.status<400&&text?JSON.parse(text):null;
  }
  function checkStatus(row,expected){
    assert.equal(row.outcome,expected.outcome);
    assert.equal(new Date(row.submittedAt).toISOString(),expected.instant);
  }
  function checkLegacy(row,expected,reference){
    assert.deepEqual(Object.keys(row).sort(),['outcome','reference','submittedAt']);
    assert.equal(row.reference,reference);
    checkStatus(row,expected);
  }

  await req(null,verified(closed),401);
  await req(null,legacy(closed),401);
  await req(null,form(closed),404); // closed entry form, active public school
  await req(null,form(closed,willow),404); // open row, hidden branding
  await req(null,form(closed,inactive),404); // open row and branding, inactive school
  for(const actor of ['unverifiedOwner','willowOwner','owner','secondOwner'])
    assert.deepEqual(await req(actor,'/me/schools',200),[],'the applicant has no school membership');

  const unverifiedBefore=await req('unverifiedOwner',legacy(unverified),200);
  checkLegacy(unverifiedBefore,applicant('OPEN',utc(5,'09:10')),'QA-REF-STATUS-5');
  await req('unverifiedOwner',verified(unverified),403);
  await req('unverifiedOwner',verified('missing-form'),403);
  await req('unverifiedOwner',verified(closed,inactive),403);
  const ownerBefore=await req('owner',legacy(closed),200);
  checkLegacy(ownerBefore,applicant('OPEN',utc(1,'09:10')),'QA-REF-STATUS-1');
  const ownerResult=await req('owner',verified(closed),200);
  assert.deepEqual(ownerResult,{outcome:ownerBefore.outcome,submittedAt:ownerBefore.submittedAt});
  const secondBefore=await req('secondOwner',legacy(closed),200);
  checkLegacy(secondBefore,applicant('REJECTED',utc(6,'09:10')),'QA-REF-STATUS-6');
  assert.deepEqual(await req('secondOwner',verified(closed),200),{outcome:secondBefore.outcome,submittedAt:secondBefore.submittedAt});
  assert.notEqual(ownerResult.submittedAt,secondBefore.submittedAt,'same form preserves separate original submissions');

  for(const [key,outcome,day] of [['admitted-application','ADMITTED',2],['rejected-application','REJECTED',3],['withdrawn-application','WITHDRAWN',4]]){
    const old=await req('owner',legacy(key),200);
    checkLegacy(old,applicant(outcome,utc(day,'09:10')),'QA-REF-STATUS-'+day);
    assert.deepEqual(await req('owner',verified(key),200),{outcome:old.outcome,submittedAt:old.submittedAt});
    await req('secondOwner',verified(key),404);
  }
  await req('owner',verified(unverified),404);
  await req('owner',verified('empty-application'),404);
  await req('owner',verified('not-our-form'),404);
  await req('owner',verified('bad_FORM'),404);
  await req('owner',verified('z'.repeat(49)),404);
  await req('owner',verified(closed,'missing-school'),404);
  await req('owner',verified(closed,inactive),404); // fixture contains an exact owned historical submission
  await req('owner',legacy(closed,inactive),404);
  await req('owner',verified(closed,willow),404);
  await req('willowOwner',verified(closed),404);
  const will=await req('willowOwner',legacy(closed,willow),200);
  checkLegacy(will,applicant('ADMITTED',utc(7,'09:10')),'QA-REF-STATUS-7');
  assert.deepEqual(await req('willowOwner',verified(closed,willow),200),{outcome:will.outcome,submittedAt:will.submittedAt});

  // Staff can access the existing authorized case contents, not the applicant's receipt/status.
  assert.deepEqual(await req('staff','/schools/'+cedar+'/admission-cases/'+id(3,1)+'/form-answers',200),
    [{label:'QA Private Answer Preference',selected:'QA Private Answer First'}]);
  await req('staff',verified(closed),404);
  await req('staff',verified(closed,willow),404);
  await req('staff',legacy(closed),404);
  for(const method of ['POST','PUT','PATCH','DELETE'])await req('owner',verified(closed),[403,405],{method,body:{}});
  assert.deepEqual(await req('owner',verified(closed),200),ownerResult);
  assert.deepEqual(await req('owner',legacy(closed),200),ownerBefore);
  assert.deepEqual(await req('secondOwner',legacy(closed),200),secondBefore);
  assert.deepEqual(await req('unverifiedOwner',legacy(unverified),200),unverifiedBefore);
});

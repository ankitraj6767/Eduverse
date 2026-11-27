import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {test} from 'node:test';

const api='http://127.0.0.1:8080/api/v1/schools/';
const cedar='ab100000-0000-4000-8000-000000000001';
const holder='abe10000-0000-4000-8000-000000000001', outsider='abe10000-0000-4000-8000-000000000002';
const book='abe40000-0000-4000-8000-000000000001', ordinary='abe40000-0000-4000-8000-000000000002';
const copy='abe50000-0000-4000-8000-000000000001', ordinaryCopy='abe50000-0000-4000-8000-000000000002';
const holderOp='abe60000-0000-4000-8000-000000000001', outsiderOp='abe60000-0000-4000-8000-000000000002';
const ordinaryOp='abe60000-0000-4000-8000-000000000003', reserveOp='abe60000-0000-4000-8000-000000000004';
const own='/my-library/reservations',staff='/library/reservation-capabilities';
const queue='/library/books/'+book+'/reservations',reserve='/my-library/books/'+book+'/reservations';
const linked=own+'/children/'+holder;
const issue=(edition,item)=>'/library/books/'+edition+'/copies/'+item+'/loans';
const uuid=/^[\da-f]{8}(?:-[\da-f]{4}){3}-[\da-f]{12}$/;

test('signed one-copy FIFO wins the checkout race and does not alter ordinary issue and return', {timeout:75_000},async()=>{
  const fixture=process.env.EDUVERSE_SMOKE_LIBRARY_RESERVATIONS_FIXTURE;
  if(!fixture)throw new Error('Prepare the disposable signed library reservation fixture first.');
  const {tokens}=JSON.parse(await readFile(fixture,'ascii'));
  const actors=['registrar','reviewer','publisher','guardian','student'];
  function token(actor){
    const raw=tokens?.[actor];
    if(typeof raw!=='string'||!/^[-\w]+\.[-\w]+\.[-\w]+$/.test(raw))throw new Error('Missing signed synthetic bearer for '+actor);
    return raw;
  }
  const subjects=actors.map(actor=>JSON.parse(Buffer.from(token(actor).split('.')[1],'base64url')).sub);
  assert.equal(new Set(subjects).size,5);
  assert.ok(subjects.every(subject=>uuid.test(subject)));
  async function req(actor,path,status,method='GET',body){
    const headers=new Headers({Authorization:'Bearer '+token(actor)});
    if(body)headers.set('Content-Type','application/json');
    const result=await fetch(api+cedar+path,{
      method,headers,body:body?JSON.stringify(body):undefined,redirect:'error',signal:AbortSignal.timeout(8_000),
    });
    assert.equal(result.status,status,actor+' '+method+' '+path);
    if(status>=400)return null;
    if(path.startsWith('/library/')||path.startsWith('/my-library/'))assert.equal(result.headers.get('cache-control'),'no-store');
    return result.json();
  }
  const body=(operationId,studentId,dueOn)=>({operationId,studentId,dueOn});
  const date=(today,days)=>new Date(Date.parse(today+'T00:00:00Z')+days*86_400_000).toISOString().slice(0,10);
  const hidden=[...subjects,holderOp,outsiderOp,ordinaryOp,reserveOp];
  const minimal=(rows,fields)=>{
    for(const row of rows){
      assert.deepEqual(Object.keys(row).sort(),fields);
      for(const value of hidden)assert.ok(!JSON.stringify(row).includes(value));
    }
  };
  for(const actor of ['student','guardian'])assert.deepEqual(await req(actor,own+'/capabilities',200),{enabled:false,canReadLinkedChildren:false});
  await req('reviewer',staff,403);
  await req('student',reserve,403,'POST',{operationId:reserveOp});
  await req('reviewer','/modules/library_reservations',403,'PUT',{enabled:true,expectedRevision:0});
  await req('registrar','/modules/library_reservations',200,'PUT',{enabled:true,expectedRevision:0});
  assert.deepEqual(await req('student',own+'/capabilities',200),{enabled:true,canReadLinkedChildren:false});
  assert.deepEqual(await req('guardian',own+'/capabilities',200),{enabled:false,canReadLinkedChildren:true});
  assert.deepEqual(await req('reviewer',staff,200),{canRead:true,canManage:false});
  await req('publisher',staff,403);
  await req('guardian',own,404);
  await req('student',linked,404);
  await req('guardian',own+'/children/'+outsider,404);
  await req('guardian',reserve,404,'POST',{operationId:reserveOp});
  await req('publisher',queue,403);

  const loanCapability=await req('registrar','/library/loan-capabilities',200);
  assert.match(loanCapability.schoolToday,/^\d{4}-\d{2}-\d{2}$/);
  const dueOn=date(loanCapability.schoolToday,2);
  const eligible=await req('registrar','/library/borrowers',200);
  // Independent positive eligibility: the losing learner was not rejected as an invalid borrower.
  assert.deepEqual(new Set(eligible.map(row=>row.studentId)),new Set([holder,outsider]));
  const offer=await req('student',reserve,201,'POST',{operationId:reserveOp});
  assert.ok(uuid.test(offer.id));
  assert.deepEqual(offer,{id:offer.id,revision:0});
  assert.deepEqual(await req('student',reserve,200,'POST',{operationId:reserveOp}),offer);
  const ready=await req('student',own,200);
  assert.equal(ready.length,1);
  assert.equal(ready[0].id,offer.id);
  assert.equal(ready[0].bookId,book);
  assert.equal(ready[0].state,'READY');
  assert.equal(ready[0].position,1);
  assert.match(ready[0].expiresOn,/^\d{4}-\d{2}-\d{2}$/);
  const fields=['bookId','expiresOn','id','position','revision','state','title'];
  minimal(ready,fields);
  assert.deepEqual(await req('guardian',linked,200),ready);
  const staffQueue=await req('reviewer',queue,200);
  assert.deepEqual(staffQueue,[{id:offer.id,studentId:holder,cursor:1,position:1,state:'READY',expiresOn:ready[0].expiresOn,revision:0}]);
  minimal(staffQueue,['cursor','expiresOn','id','position','revision','state','studentId']);
  await req('reviewer',queue+'/'+offer.id+'/cancellation',403,'PUT',{expectedRevision:0});

  const holderBody=body(holderOp,holder,dueOn), outsiderBody=body(outsiderOp,outsider,dueOn);
  // The same promise barrier releases two separately authenticated staff HTTP POSTs together.
  let start;
  const gate=new Promise(resolve=>{start=resolve;});
  const away=gate.then(()=>req('publisher',issue(book,copy),409,'POST',outsiderBody));
  const home=gate.then(()=>req('registrar',issue(book,copy),201,'POST',holderBody));
  start();
  const [,loan]=await Promise.all([away,home]);
  assert.ok(uuid.test(loan.id));
  assert.equal(loan.studentId,holder);
  assert.equal(loan.copyId,copy);
  assert.deepEqual(await req('registrar',issue(book,copy),200,'POST',holderBody),loan);
  await req('publisher',issue(book,copy),409,'POST',{...outsiderBody,operationId:holderOp});
  await req('publisher',issue(book,copy),409,'POST',outsiderBody);
  assert.deepEqual(await req('student',reserve,200,'POST',{operationId:reserveOp}),offer);
  const final=[{...ready[0],state:'FULFILLED',position:null,revision:1}];
  assert.deepEqual(await req('student',own,200),final);
  assert.deepEqual(await req('guardian',linked,200),final);
  minimal(final,fields);
  assert.deepEqual(await req('reviewer',queue,200),[]);

  const regularBody=body(ordinaryOp,outsider,dueOn);
  const simple=await req('publisher',issue(ordinary,ordinaryCopy),201,'POST',regularBody);
  assert.equal(simple.studentId,outsider);
  assert.equal(simple.copyId,ordinaryCopy);
  assert.equal(simple.returnedOn,null);
  assert.deepEqual(await req('publisher',issue(ordinary,ordinaryCopy),200,'POST',regularBody),simple);
  const returned=await req('publisher','/library/loans/'+simple.id+'/return',200,'PUT');
  assert.match(returned.returnedOn,/^\d{4}-\d{2}-\d{2}$/);
  assert.deepEqual(await req('publisher','/library/loans/'+simple.id+'/return',200,'PUT'),returned);
  const staffLoans=await req('registrar','/library/loans',200);
  assert.deepEqual(new Set(staffLoans.map(row=>row.id)),new Set([loan.id,simple.id]));
  assert.equal(staffLoans.length,2);
  assert.equal(staffLoans.find(row=>row.id===loan.id).returnedOn,null);
  assert.deepEqual(await req('guardian',own+'/children/'+outsider,404),null);
});

import {expect,test,type Page} from '@playwright/test';
const full='ad810dfb-13af-4292-91df-6737e247156e',reader='bb132b93-837b-4705-898a-e9634a98b6df',writer='d4e0ccbe-3865-4336-8c1d-8dd59c2cbef7',
  libraryOnly='34a95d45-43a7-44ad-bb47-9608771636f2',off='0959eacb-be63-483e-9fb3-9b3c679727d5';
const book='46022a8c-f3f7-44e6-a846-430e5447e70a',other='b5cc20e1-96a2-43f3-b2d9-21e89b132082',
  unrecognized='f7e3eb22-1d67-48e5-afde-68783bae0a56';
const reservation='4ba4fab0-3e36-47fd-9b40-2331cdb61523',borrower='5dbb0793-7445-46c5-be6c-384b543352ac';
const space=(school:string)=>'/workspace/'+school;
const holds=(school:string,id?:string)=>space(school)+'/library-reservations'+(id?'/'+id:'');
const stats='http://127.0.0.1:8024/health/staff-library-reservations';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('exact queue uses a stable cursor, separates permissions and does not preload from workspace nav',async({page,request})=>{
  await signIn(page);
  for(const school of [off,libraryOnly]){
    await page.goto(space(school));
    await expect(page.getByRole('link',{name:'Staff library reservations',exact:true})).toHaveCount(0);
    expect((await page.goto(holds(school)))?.status()).toBe(404);
  }
  await page.goto(space(reader));
  const entry=page.getByRole('link',{name:'Staff library reservations',exact:true});
  await expect(entry).toBeVisible();
  const before=(await(await request.get(stats)).json()).filter(({tenant}:{tenant:string})=>tenant===reader);
  expect(before.map(({route}:{route:string})=>route)).toEqual(['reservation-capabilities']);
  await entry.click();
  await page.getByLabel('Known book ID').fill(book);
  await page.getByRole('button',{name:'Open exact book workspace'}).click();
  await expect(page.getByRole('heading',{name:'Position 1 · Ready'})).toBeVisible();
  await expect(page.getByText('Borrower reference: '+borrower+'.')).toBeVisible();
  await expect(page.getByText('Review cancellation',{exact:true})).toHaveCount(0);
  expect((await page.goto(holds(reader,book)))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('link',{name:'Next page'})).toHaveAttribute('href',holds(reader,book)+'?after=80');
  await page.getByRole('link',{name:'Next page'}).click();
  await expect(page.getByRole('heading',{name:'Position 23 · Waiting'})).toBeVisible();
  expect((await page.goto(holds(reader,unrecognized)))?.status()).toBe(404);
});
test('guided cancellation rechecks the current queue; manage-only exact cancellation performs no queue read',async({page,context,request})=>{
  await signIn(page);
  await page.goto(holds(full,book));
  const old=await context.newPage();
  await old.goto(holds(full,book));
  const form=(tab:Page)=>tab.getByRole('form',{name:'Cancel exact reservation at position 1'});
  for(const tab of [page,old]){
    await tab.getByRole('listitem').first().getByText('Review cancellation',{exact:true}).click();
    await expect(form(tab).getByRole('button',{name:'Cancel reviewed reservation'})).toBeDisabled();
    await form(tab).getByRole('checkbox').check();
  }
  await form(page).getByRole('button',{name:'Cancel reviewed reservation'}).click();
  await expect(page.getByText('Borrower reference: '+borrower+'.')).toHaveCount(0);
  await form(old).getByRole('button',{name:'Cancel reviewed reservation'}).click();
  await expect(form(old).getByRole('alert')).toContainText('availability or revision changed');
  await old.close();
  expect((await page.goto(holds(writer,book)+'?after=80'))?.status()).toBe(404);
  await page.goto(holds(writer,other));
  await expect(page.getByRole('region',{name:'Live reservation queue'})).toHaveCount(0);
  const known=page.getByRole('form',{name:'Cancel a known exact reservation'});
  const fill=async()=>{
    await known.getByLabel('Known reservation ID').fill(reservation);
    await known.getByLabel('Reviewed revision').fill('0');
    await known.getByRole('checkbox').check();
    await known.getByRole('button',{name:'Cancel reviewed reservation'}).click();
  };
  await fill();
  await expect(known.getByRole('alert')).toContainText('not available for cancellation');
  await page.goto(holds(writer,book));
  await fill();
  await expect(known.getByText('Receipt:',{exact:false})).toBeVisible();
  await expect(page.getByText(borrower,{exact:false})).toHaveCount(0);
  const calls=(await(await request.get(stats)).json()) as {tenant:string;method:string;route:string;body?:{expectedRevision:number}}[];
  expect(calls.filter(row=>row.tenant===writer&&row.route!=='reservation-capabilities').map(row=>row.method)).toEqual(['PUT','PUT']);
  expect(calls.filter(row=>row.tenant===full&&row.method==='PUT')).toHaveLength(1);
  expect(calls.filter(row=>row.method==='PUT').map(row=>row.body)).toEqual([{expectedRevision:0},{expectedRevision:0},{expectedRevision:0}]);
});

test('an incomplete hold queue blocks reviewed cancellation and recovers only on exact manual retry',async({page,context,request})=>{
  await signIn(page);
  const retryBook='b6d1b34c-9078-408b-b259-9bb708a3f9f9',samePage=holds(full,retryBook)+'?after=80';
  const trace=async()=>(await(await request.get(stats)).json() as
    {tenant:string;route:string;method:string;after?:number;limit?:number;status?:number}[])
    .filter(row=>row.tenant===full&&(row.route==='books/'+retryBook+'/reservations'||row.route.startsWith('books/'+retryBook+'/reservations/')));
  const prior=(await trace()).length;
  await page.goto(samePage);
  await expect(page.getByRole('heading',{name:'Position 21 · Waiting'})).toBeVisible();
  await page.getByRole('listitem').filter({has:page.getByRole('heading',{name:'Position 21 · Waiting'})})
    .getByText('Review cancellation',{exact:true}).click();
  const cancel=page.getByRole('form',{name:'Cancel exact reservation at position 21'});
  await cancel.getByRole('checkbox').check();
  await cancel.getByRole('button',{name:'Cancel reviewed reservation'}).click();
  await expect(cancel.getByRole('alert')).toHaveText('The exact queue entry could not be rechecked. Nothing was submitted.');
  await expect(cancel.getByText('Receipt:',{exact:false})).toHaveCount(0);

  const refresh=await context.newPage();
  try{
    await refresh.goto(samePage);
    await expect(refresh.getByRole('heading',{name:'This reservation queue page could not be verified'})).toBeVisible();
    await expect(refresh.getByText('Borrower reference:',{exact:false})).toHaveCount(0);
    await expect(refresh.getByText('Review cancellation',{exact:true})).toHaveCount(0);
    await expect(refresh.getByText('No eligible live reservations on this page.',{exact:true})).toHaveCount(0);
    const retry=refresh.getByRole('link',{name:'Retry this reservation queue page'});
    await expect(retry).toHaveAttribute('href',samePage);
    await retry.click();
    await expect(refresh.getByRole('heading',{name:'Position 21 · Waiting'})).toBeVisible();
    await expect(refresh.getByRole('heading',{name:'Position 23 · Waiting'})).toBeVisible();
    const calls=(await trace()).slice(prior);
    expect(calls.map(({method,after,limit,status})=>({method,after,limit,status}))).toEqual(
      [200,206,206,200].map(status=>({method:'GET',after:80,limit:21,status})));
  }finally{await refresh.close();}
});

test('a staff cancellation with an untrusted acknowledgement shows no receipt and needs exact queue reload', async ({page,request})=>{
  const receiptBook='506d7d50-e328-4ea3-88e7-0ac5e0b5bb70';
  const queue='books/'+receiptBook+'/reservations';
  const exact=holds(full,receiptBook);
  const trace=async()=>(await(await request.get(stats)).json() as {tenant:string;route:string;method:string;body?:object}[])
    .filter(row=>row.tenant===full&&(row.route===queue||row.route.startsWith(queue+'/')));
  await signIn(page);
  await page.goto(exact);
  await expect(page.getByRole('heading',{name:'Position 1 · Ready'})).toBeVisible();
  await page.getByText('Review cancellation',{exact:true}).click();
  const cancel=page.getByRole('form',{name:'Cancel exact reservation at position 1'});
  await cancel.getByRole('checkbox').check();
  await cancel.getByRole('button',{name:'Cancel reviewed reservation'}).click();
  await expect(cancel.getByRole('alert')).toContainText('The change was not confirmed.');
  await expect(cancel.getByText('Receipt:',{exact:false})).toHaveCount(0);
  const beforeRead=await trace();
  expect(beforeRead.filter(row=>row.method==='PUT')).toMatchObject([{route:queue+'/'+reservation+'/cancellation',body:{expectedRevision:0}}]);
  await page.reload();
  await expect(page.getByText('No eligible live reservations on this page.',{exact:true})).toBeVisible();
  expect((await trace()).slice(beforeRead.length).map(row=>[row.method,row.route])).toEqual([['GET',queue]]);
});

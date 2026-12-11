import {expect,test,type Page} from '@playwright/test';

const schoolId='3b7c88ca-befe-4393-81e8-352f27aa03a2';
const manager='/workspace/'+schoolId+'/library-circulation';
const reader='/workspace/b9d751a8-4961-4c8c-987e-9b6992396f72/library-circulation';
const unprivileged='/workspace/836fe27e-a88d-4222-9ecf-fa8e8f5a450d/library-circulation';
const stats='http://127.0.0.1:8024/health/staff-circulation';

async function login(page:Page) {
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('catalogue managers do not inherit circulation; circulation readers cannot search borrowers or issue',async({page,request})=>{
  await login(page);
  const original=await (await request.get(stats)).json();
  expect((await page.goto(unprivileged))?.status()).toBe(404);
  await page.goto(reader);
  await expect(page.getByRole('heading',{name:'Library circulation'})).toBeVisible();
  await expect(page.getByRole('link',{name:'Review a new loan'})).toHaveCount(0);
  expect((await page.goto(reader+'/issue'))?.status()).toBe(404);
  expect(await (await request.get(stats)).json()).toEqual(original);
});
test('typed accession shows only the exact private copy and selection does not issue it',async({page,request})=>{
  await login(page);
  const calls=async()=>(await (await request.get(stats)).json()) as {event:string;search?:string}[];
  const before=await calls();
  await page.goto(manager);
  await page.getByRole('link',{name:'Review a new loan'}).click();
  const lookup=page.getByRole('region',{name:'Find a copy by exact accession'});
  const code=lookup.getByLabel('Exact accession code');
  const check=lookup.getByRole('button',{name:'Check accession',exact:true});
  const select=lookup.getByRole('button',{name:'Select this exact copy'});
  await code.fill('BOOK.COPY');
  await check.click();
  await expect(lookup.getByRole('status')).toHaveText('No exact lendable copy was returned for this accession.');
  await expect(lookup.getByText('Fictional physical edition · BOOK.COPY-A',{exact:true})).toHaveCount(0);
  await expect(select).toHaveCount(0);
  await code.fill('book.copy-a');
  await check.click();
  await expect(lookup.getByRole('status')).toHaveText('Fictional physical edition · BOOK.COPY-A');
  await select.click();
  await expect(select).toHaveAttribute('aria-pressed','true');
  const details=page.getByRole('region',{name:'Selected loan details'});
  await expect(details.getByText('Copy: Fictional physical edition · BOOK.COPY-A',{exact:true})).toBeVisible();
  await expect(details.getByRole('button',{name:'Review loan',exact:true})).toBeDisabled();
  expect((await calls()).slice(before.length)).toEqual([
    {event:'copies',search:'book.copy'},{event:'copies',search:'book.copy-a'},
  ]);
});
test('an explicitly reviewed lost issue replays the encrypted same operation after reload; exact return is idempotent',async({page,context,request})=>{
  await login(page);
  await page.setViewportSize({width:320,height:820});
  const issueUrl=manager+'/issue';
  const calls=async()=>(await (await request.get(stats)).json()) as {event:string;operationId?:string}[];
  await page.goto(manager);
  await page.getByRole('link',{name:'Review a new loan'}).click();
  await page.getByLabel('Title or accession starts with').fill('Fictional');
  await page.getByRole('button',{name:'Search copies'}).click();
  await page.getByRole('button',{name:'Select Fictional physical edition · BOOK.COPY-A'}).click();
  await page.getByLabel('Borrower name starts with').fill('Fictional');
  await page.getByRole('button',{name:'Search borrowers'}).click();
  await page.getByRole('button',{name:'Select Fictional Borrower · ref 9542ec26'}).click();
  await page.getByLabel('Due date (school local)').fill('2026-11-29');
  await page.getByRole('button',{name:'Review loan',exact:true}).click();
  const review=page.getByRole('region',{name:'Review this exact loan'});
  await expect(review.getByText('2026-11-29',{exact:false})).toBeVisible();
  await expect(review.getByText('BOOK.COPY-A',{exact:false})).toBeVisible();
  await expect(review.getByRole('button',{name:'Issue reviewed loan'})).toBeDisabled();
  expect((await calls()).filter(({event})=>event==='issue')).toHaveLength(0);
  expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(320);
  await review.getByLabel('I confirm this exact physical copy').check();
  await review.getByRole('button',{name:'Issue reviewed loan'}).click();
  await expect(page.getByText('The issue could not be confirmed',{exact:false})).toBeVisible();
  const pending=await page.evaluate((id)=>sessionStorage.getItem('eduverse-library-pending:'+id),schoolId);
  expect(pending?.split('.')).toHaveLength(5);
  expect(pending).not.toContain('Fictional Borrower');
  expect(pending).not.toContain('ec0ef26e');

  const countBeforeRecovery=(await calls()).filter(({event})=>event==='copies').length;
  await page.evaluate(({id,ticket})=>sessionStorage.setItem('eduverse-library-pending:'+id,ticket+'invalid'),{id:schoolId,ticket:pending!});
  await page.goto(issueUrl);
  await page.getByRole('button',{name:'Resume exact review'}).click();
  await expect(page.getByRole('heading',{name:'The retry reference is no longer valid'})).toBeVisible();
  expect((await calls()).filter(({event})=>event==='issue')).toHaveLength(1);
  await page.evaluate(({id,ticket})=>sessionStorage.setItem('eduverse-library-pending:'+id,ticket),{id:schoolId,ticket:pending!});
  await page.goto(issueUrl);
  await page.getByRole('button',{name:'Resume exact review'}).click();
  await expect(review.getByText('Fictional Borrower',{exact:false})).toBeVisible();
  await review.getByLabel('I confirm this exact physical copy').check();
  await review.getByRole('button',{name:'Retry same issue'}).click();
  await expect(page.getByRole('status')).toContainText('already recorded');
  const issued=(await calls()).filter(({event})=>event==='issue');
  expect(issued).toHaveLength(2);
  expect(issued[1].operationId).toEqual(issued[0].operationId);
  expect((await calls()).filter(({event})=>event==='copies')).toHaveLength(countBeforeRecovery);

  await page.getByRole('link',{name:'Open exact recorded loan'}).click();
  await expect(page.getByRole('heading',{name:'Exact loan record'})).toBeVisible();
  expect(await page.content()).not.toContain('never-expose-synthetic-contact');
  const stale=await context.newPage();
  await stale.goto(page.url());
  for (const tab of [page,stale]) await tab.getByText('Review physical return',{exact:true}).click();
  const form=page.getByRole('form',{name:'Record this physical return'});
  await form.getByRole('button',{name:'Record physical return'}).click();
  expect((await calls()).filter(({event})=>event==='return')).toHaveLength(0);
  for (const tab of [page,stale]) {
    const returnForm=tab.getByRole('form',{name:'Record this physical return'});
    await returnForm.getByLabel('I confirm this exact physical copy has been returned.').check();
    await returnForm.getByRole('button',{name:'Record physical return'}).click();
    await expect(tab.getByText('Returned:',{exact:false})).toBeVisible();
  }
  expect((await calls()).filter(({event})=>event==='return')).toHaveLength(1);
  await stale.close();
  await page.getByRole('link',{name:'Back to circulation'}).click();
  await expect(page.getByRole('region',{name:'Loan records'}).getByRole('listitem')).toHaveCount(1);
});

import { expect, test } from '@playwright/test';

const school='5300ac19-c9bd-4c59-b499-111556b4d808';
const book='23c3fc8a-af61-4c48-b1f0-fc361bebc603';
const copy='ee695ea4-b7d0-4218-a58c-61c039ea6502';
const nextBorrower='274ada21-2e6c-4fbb-b56d-dd64c7afd302';
const firstLoan='98a6f9ac-637b-45c8-83d3-b4ff011e9301';
const nextLoan='98a6f9ac-637b-45c8-83d3-b4ff011e9302';
const circulation='/workspace/'+school+'/library-circulation';
const queue='/workspace/'+school+'/library-reservations/'+book;
const health='http://127.0.0.1:8024/health/staff-library-hold-handoff';

test('physical return frees one copy for the exact next hold but only explicit reviewed issue creates the next loan',async({page,request})=>{
  test.setTimeout(120_000);
  const changes=async()=> (await request.get(health)).json();
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();

  await page.goto(queue);
  await expect(page.getByRole('heading',{name:'Position 1 · Waiting'})).toBeVisible();
  await expect(page.getByText('Borrower reference: '+nextBorrower+'.')).toBeVisible();
  expect(await changes()).toEqual([]);

  await page.goto(circulation+'/'+firstLoan);
  await expect(page.getByRole('heading',{name:'Exact loan record'})).toBeVisible();
  await expect(page.getByText(/^Borrower:\s*Synthetic first handoff learner$/)).toBeVisible();
  await page.getByText('Review physical return',{exact:true}).click();
  const form=page.getByRole('form',{name:'Record this physical return'});
  await form.getByRole('checkbox').check();
  await form.getByRole('button',{name:'Record physical return'}).click();
  await expect(page).toHaveURL(circulation+'/'+firstLoan);
  const exactReturned=page.getByRole('region',{name:'Exact loan record'});
  await expect(exactReturned.getByText(/^Borrower:\s*Synthetic first handoff learner$/)).toBeVisible();
  await expect(exactReturned.getByText(/^Returned:\s*2090-06-01$/)).toBeVisible();
  await expect(form).toHaveCount(0);
  expect(await changes()).toMatchObject([
    {action:'return',method:'PUT',loan:firstLoan,history:{loanCount:1,returned:'2090-06-01',oldHoldLoan:firstLoan,nextHoldLoan:null}},
  ]);

  await page.goto(queue);
  await expect(page.getByRole('heading',{name:'Position 1 · Ready'})).toBeVisible();
  await expect(page.getByText('Borrower reference: '+nextBorrower+'.')).toBeVisible();
  await page.goto(circulation);
  const loans=page.getByRole('region',{name:'Loan records'});
  await expect(loans.getByRole('link',{name:/returned 2090-06-01/})).toHaveAttribute('href',circulation+'/'+firstLoan);
  await expect(loans.getByText(/^Borrower:\s*Synthetic next handoff learner$/)).toHaveCount(0);
  expect(await changes()).toMatchObject([{action:'return',method:'PUT',loan:firstLoan,history:{loanCount:1,oldHoldLoan:firstLoan,nextHoldLoan:null}}]);

  await page.getByRole('link',{name:'Review a new loan'}).click();
  await page.getByLabel('Title or accession starts with').fill('FIFO-HANDOFF-1');
  await page.getByRole('button',{name:'Search copies'}).click();
  await page.getByRole('button',{name:'Select Synthetic one-copy title · FIFO-HANDOFF-1',exact:true}).click();
  await page.getByLabel('Borrower name starts with').fill('Synthetic next');
  await page.getByRole('button',{name:'Search borrowers'}).click();
  await page.getByRole('button',{name:'Select Synthetic next handoff learner · ref '+nextBorrower.slice(-8),exact:true}).click();
  await page.getByLabel('Due date (school local)').fill('2090-06-08');
  await page.getByRole('button',{name:'Review loan',exact:true}).click();
  const confirm=page.getByRole('form',{name:'Confirm exact library issue'});
  await expect(confirm.getByRole('button',{name:'Issue reviewed loan'})).toBeDisabled();
  expect(await changes()).toHaveLength(1);
  await confirm.getByRole('checkbox').check();
  await confirm.getByRole('button',{name:'Issue reviewed loan'}).click();
  const next=page.getByRole('link',{name:'Open exact recorded loan'});
  await expect(next).toHaveAttribute('href',circulation+'/'+nextLoan);
  await next.click();
  await expect(page.getByText(/^Borrower:\s*Synthetic next handoff learner$/)).toBeVisible();
  await expect(page.getByText('On loan',{exact:true})).toBeVisible();

  await page.goto(circulation+'/'+firstLoan);
  await expect(page.getByText(/^Borrower:\s*Synthetic first handoff learner$/)).toBeVisible();
  await expect(page.getByText(/^Returned:\s*2090-06-01$/)).toBeVisible();
  await page.goto(queue);
  await expect(page.getByText('No eligible live reservations on this page.',{exact:true})).toBeVisible();
  expect(await changes()).toMatchObject([
    {action:'return',method:'PUT',loan:firstLoan,history:{loanCount:1,returned:'2090-06-01',oldHoldLoan:firstLoan,nextHoldLoan:null}},
    {action:'issue',method:'POST',loan:nextLoan,student:nextBorrower,book,copy,
      history:{loanCount:2,returned:'2090-06-01',oldHoldLoan:firstLoan,nextHoldLoan:nextLoan}},
  ]);
});

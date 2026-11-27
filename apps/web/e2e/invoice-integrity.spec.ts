import {expect,test,type Page} from '@playwright/test';
const school='a509f140-6adf-4a60-ae2d-84a2f6416037',denied='c24eb8c5-4f64-48d3-8be8-eb090fc619af',
  invoice='55f6d177-2c8c-45c6-a62d-27aa88f92182',review='b097b289-8e04-4b7f-8e54-fe3e2d010ab6',
  malformed='6b7bccc0-78f5-4b13-8e46-39fad91e28f8',draft='27277528-389c-4dd8-b654-81aca65fe31f',absent='2837ac2d-2c88-48db-8904-3474fbbdca01',
  hiddenStudent='9c313c4c-58d1-4caa-b6ea-9462f0a4b169';
const invoicePage=(tenant:string,id:string)=>'/workspace/'+tenant+'/fees/invoices/'+id;
const check=(tenant:string,id:string)=>invoicePage(tenant,id)+'/integrity';
const stats='http://127.0.0.1:8024/health/invoice-integrity';
type Trace={tenant:string;id:string;operation?:string;method:string}[];
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('issued exact invoice entry is deliberate and integrity shows large decimal amounts losslessly without personal records',async({page,request})=>{
  await signIn(page);
  await page.goto(invoicePage(school,draft));
  await expect(page.getByRole('link',{name:'Ledger integrity check'})).toHaveCount(0);
  expect((await page.goto(check(school,draft)))?.status()).toBe(404);
  expect((await page.goto(check(school,absent)))?.status()).toBe(404);
  expect((await page.goto(check(denied,invoice)))?.status()).toBe(404);
  await page.goto(invoicePage(school,invoice));
  const link=page.getByRole('link',{name:'Ledger integrity check'});
  await expect(link).toBeVisible();
  const initial=await(await request.get(stats)).json() as Trace;
  expect(initial.filter(call=>call.id===invoice).map(call=>call.operation)).toEqual([undefined]);
  await link.click();
  await expect(page.getByRole('heading',{name:'Issued-invoice ledger integrity'})).toBeVisible();
  await expect(page.getByText('Fully recorded',{exact:true})).toBeVisible();
  await expect(page.getByText('INR 9,007,199,254,740,993,123,456.78',{exact:true})).toBeVisible();
  await expect(page.getByText('INR 9,007,199,254,740,993,123,356.77',{exact:true})).toBeVisible();
  await expect(page.locator('main')).not.toContainText(hiddenStudent);
  await expect(page.getByRole('button',{name:/export|refund|reverse|record|charge|pay/i})).toHaveCount(0);
  expect((await page.goto(check(school,invoice)))?.headers()['cache-control']).toContain('no-store');
  const trace=await(await request.get(stats)).json() as Trace;
  expect(trace.filter(call=>call.id===invoice).map(call=>call.operation)).toEqual([undefined,'recorded-payments/integrity','recorded-payments/integrity']);
  expect(trace.some(call=>call.tenant===denied)).toBe(false);
  expect(trace.every(call=>call.method==='GET')).toBe(true);
});
test('unsupported currency and incomplete schedules do not fabricate balances; malformed data fail closed',async({page})=>{
  await signIn(page);
  await page.goto(check(school,review));
  await expect(page.getByText('Needs review',{exact:true})).toBeVisible();
  await expect(page.getByText('Issued invoice lines are missing.')).toBeVisible();
  await expect(page.getByText('A currency precision is not available for this invoice.')).toBeVisible();
  await expect(page.getByText('Unavailable',{exact:true})).toHaveCount(3);
  await expect(page.getByRole('region',{name:'Ledger amounts'}).locator('dd').filter({hasText:'ZZZ 501 minor units'})).toHaveCount(2);
  await expect(page.getByText('ZZZ 0.00',{exact:true})).toHaveCount(0);
  await page.goto(check(school,malformed));
  await expect(page.getByRole('heading',{name:'Integrity information unavailable'})).toBeVisible();
  await expect(page.getByRole('region',{name:'Ledger amounts'})).toHaveCount(0);
  await expect(page.getByText('Fully recorded',{exact:true})).toHaveCount(0);
});

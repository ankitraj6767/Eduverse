import {expect,test,type BrowserContext,type Page} from '@playwright/test';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';
const base='http://localhost:3000',issuer='http://localhost:8081';
const cedar='ab100000-0000-4000-8000-000000000001',willow='ab100000-0000-4000-8000-000000000002';
const primary='af720000-0000-4000-8000-000000000010',sibling='af720000-0000-4000-8000-000000000011',peerInvoice='af720000-0000-4000-8000-000000000012';
const staff=(school=cedar,invoice=primary)=>'/workspace/'+school+'/fees/invoices/'+invoice;
const ledger=(school=cedar,invoice=primary)=>staff(school,invoice)+'/recorded-payments';
const family=(school=cedar,invoice=primary)=>'/workspace/'+school+'/my-invoices/'+invoice+'/receipts';
const phases=['context','login-recorder','login-reverser','login-family','login-peer','initial-ledgers','record-confirm','record-result','family-recorded','wrong-scope','reverse-confirm','reverse-result','staff-check','family-reversed','final-controls'] as const;
function phase(value:typeof phases[number]){
 const scratch=process.env.TMPDIR;
 if(!scratch||!/^\/tmp\/eduverse-recorded-fee-browser\.[A-Za-z0-9]+$/.test(scratch)||!phases.includes(value))throw new Error('Missing private recorded fee scratch');
 writeFileSync(join(scratch,'recorded-fee-browser.phase'),value+'\n',{encoding:'ascii',mode:0o600});
}
function password(name:string){
 const p=process.env[name];if(!p||!/^[a-f0-9]{40}$/.test(p))throw new Error('Missing disposable fixture password.');return p;
}
async function login(page:Page,context:BrowserContext,name:string,p:string,both=false){
 await page.goto('/workspace');
 await page.getByRole('button',{name:'Continue to school sign-in',exact:true}).click();
 await expect.poll(()=>new URL(page.url()).origin===issuer).toBe(true);
 expect(new URL(page.url()).pathname.startsWith('/realms/eduverse/')).toBe(true);
 await page.locator('#username').fill(name);await page.locator('#password').fill(p);await page.locator('#kc-login').click();
 await expect(page.getByRole('heading',{name:'Choose a school',exact:true})).toBeVisible();
 const cookies=(await context.cookies(base)).filter(c=>c.name==='eduverse-session');
 expect(cookies.length===1&&cookies[0]?.httpOnly===true).toBe(true);
 await expect(page.getByRole('link',{name:/Cedar School/})).toHaveCount(1);
 await expect(page.getByRole('link',{name:/Willow School/})).toHaveCount(both?1:0);
}
async function admitted(page:Page,path:string){
 const response=await page.goto(path);expect(response?.status()).toBe(200);
 expect(response?.headers()['cache-control']).toContain('no-store');
}
async function denied(page:Page,path:string,privateReference?:string){
 const result=await page.goto(path);
 expect(result?.status()===404&&new URL(result.url()).origin===base).toBe(true);
 expect(result?.headers()['cache-control']).toContain('no-store');
 if(!result)throw new Error('Missing exact private denial');
 const raw=await result.text(),shown=await page.locator('body').innerText();
 // No private receipt or learner content. Do not print raw responses.
 const markers=['Synthetic primary fee learner','Synthetic sibling fee learner','Synthetic peer fee learner','Synthetic Willow fee learner','Synthetic duplicate receipt'];
 if(privateReference)markers.push(privateReference);
 expect(markers.some(v=>raw.includes(v)||shown.includes(v))).toBe(false);
 await expect(page.getByRole('form',{name:'Record money already received'})).toHaveCount(0);
 await expect(page.getByRole('form',{name:'Reverse this recorded payment'})).toHaveCount(0);
 await expect(page.getByRole('region',{name:'Receipt history'})).toHaveCount(0);
}
async function balance(page:Page,label:string,value:string){
 const region=page.getByRole('region',{name:'Invoice balance'});
 await expect(region.getByText(label,{exact:true}).locator('..').getByText(value,{exact:true})).toBeVisible();
}
async function noFamilyReceipts(page:Page,path:string,total:string){
 await admitted(page,path);
 await balance(page,'Remaining on this invoice',total);
 await expect(page.getByText('No receipts have been recorded for this invoice.',{exact:true})).toBeVisible();
}
async function familyStatus(page:Page,reference:string,state:'Recorded'|'Reversed',remaining:string){
 await admitted(page,family());
 await balance(page,'Invoice total','KWD 1.234');
 await balance(page,'Payments counted toward this balance',state==='Recorded'?'KWD 0.501':'KWD 0.000');
 await balance(page,'Remaining on this invoice',remaining);
 const history=page.getByRole('region',{name:'Receipt history'});
 await expect(history.getByRole('listitem')).toHaveCount(1);
 const row=history.getByRole('listitem').filter({has:page.getByText(reference,{exact:true})});
 await expect(row.getByText(reference,{exact:true})).toBeVisible();
 await expect(row.getByText('KWD 0.501',{exact:true})).toBeVisible();
 await expect(row.getByText(state,{exact:true})).toBeVisible();
 await expect(page.getByText('Synthetic duplicate receipt',{exact:false})).toHaveCount(0);
 await expect(page.getByRole('form',{name:'Reverse this recorded payment'})).toHaveCount(0);
 await expect(page.getByRole('form',{name:'Record money already received'})).toHaveCount(0);
}
test('genuine staff browser records and reverses one synthetic internal receipt with linked family and peer isolation',async({browser})=>{
 if(process.env.EDUVERSE_RECORDED_FEE_SIGNED_BROWSER!=='1')throw new Error('Independent disposable recorded fee launcher required.');
 phase('context');
 const a=await browser.newContext({baseURL:base}),b=await browser.newContext({baseURL:base}),f=await browser.newContext({baseURL:base}),p=await browser.newContext({baseURL:base});
 try{
  const recorder=await a.newPage(),reverser=await b.newPage(),guardian=await f.newPage(),peer=await p.newPage();
  phase('login-recorder');await login(recorder,a,'synthetic-registrar',password('EDUVERSE_SMOKE_PASSWORD'));
  phase('login-reverser');await login(reverser,b,'synthetic-platform-operator',password('EDUVERSE_SMOKE_OPERATOR_PASSWORD'));
  phase('login-family');await login(guardian,f,'synthetic-new-member',password('EDUVERSE_SMOKE_INVITE_PASSWORD'));
  phase('login-peer');await login(peer,p,'synthetic-school-owner',password('EDUVERSE_SMOKE_OWNER_PASSWORD'),true);
  phase('initial-ledgers');
  await admitted(recorder,staff());
  const date=await recorder.getByRole('region',{name:'Invoice installment table'}).locator('time').getAttribute('datetime');
  expect(date).toMatch(/^\d{4}-\d{2}-\d{2}$/);
  if(!date)throw new Error('Missing exact synthetic invoice date');
  await recorder.getByRole('link',{name:'Recorded payments',exact:true}).click();
  await expect(recorder.getByRole('heading',{name:'Recorded fee payments',exact:true})).toBeVisible();
  await balance(recorder,'Currently recorded','KWD 0.000');
  await balance(recorder,'Remaining balance','KWD 1.234');
  await expect(recorder.getByText('No recorded receipts on this page.',{exact:true})).toBeVisible();
  await admitted(reverser,ledger());
  await expect(reverser.getByRole('form',{name:'Record money already received'})).toHaveCount(0);
  await noFamilyReceipts(guardian,family(),'KWD 1.234');
  await noFamilyReceipts(guardian,family(cedar,sibling),'KWD 0.700');
  await noFamilyReceipts(peer,family(cedar,peerInvoice),'KWD 0.900');
  await noFamilyReceipts(peer,family(willow,primary),'GBP 8.00');
  phase('record-confirm');
  const record=recorder.getByRole('form',{name:'Record money already received'});
  await expect(record.getByRole('button',{name:'Record received payment'})).toBeEnabled();
  await record.getByLabel('Amount received (KWD)').fill('0.501');
  await record.getByLabel('Received date (school local)').fill(date);
  await record.getByLabel('Received by').selectOption('CASH');
  await record.getByRole('button',{name:'Record received payment'}).click();
  await balance(recorder,'Currently recorded','KWD 0.000');
  await record.getByLabel('I confirm this money was already received').check();
  await record.getByRole('button',{name:'Record received payment'}).click();
  phase('record-result');
  const receiptStatus=record.getByRole('status');
  await expect(receiptStatus).toHaveText(/^Recorded as RCPT-[0-9A-F]{32}\. No money was moved\.$/);
  const reference=(await receiptStatus.textContent())?.match(/RCPT-[0-9A-F]{32}/)?.[0];
  if(!reference)throw new Error('Missing exact recorded reference');
  await admitted(recorder,ledger());
  await balance(recorder,'Currently recorded','KWD 0.501');await balance(recorder,'Remaining balance','KWD 0.733');
  await expect(recorder.getByRole('region',{name:'Recorded receipts'}).getByRole('listitem')).toHaveCount(1);
  await expect(recorder.getByRole('heading',{name:reference,exact:true})).toBeVisible();
  await expect(recorder.getByText('Reverse ledger entry',{exact:true})).toHaveCount(0);
  phase('family-recorded');
  await familyStatus(guardian,reference,'Recorded','KWD 0.733');
  phase('wrong-scope');
  await denied(peer,family(),reference);await denied(guardian,family(cedar,peerInvoice),reference);
  await denied(guardian,family(willow,primary),reference);await denied(recorder,ledger(willow,primary),reference);
  await denied(guardian,ledger(),reference);
  await noFamilyReceipts(guardian,family(cedar,sibling),'KWD 0.700');
  phase('reverse-confirm');
  await admitted(reverser,ledger());
  await expect(reverser.getByRole('form',{name:'Record money already received'})).toHaveCount(0);
  const row=reverser.getByRole('region',{name:'Recorded receipts'}).getByRole('listitem')
   .filter({has:reverser.getByRole('heading',{name:reference,exact:true})});
  await row.getByText('Reverse ledger entry',{exact:true}).click();
  const reverse=row.getByRole('form',{name:'Reverse this recorded payment'});
  await expect(reverse.getByRole('button',{name:'Confirm ledger reversal'})).toBeEnabled();
  await reverse.getByLabel('Reason (no personal or bank details)').fill('Synthetic duplicate receipt');
  await reverse.getByRole('button',{name:'Confirm ledger reversal'}).click();
  await balance(reverser,'Currently recorded','KWD 0.501');
  await reverse.getByLabel('I understand this reversal does not send a refund.').check();
  await reverse.getByRole('button',{name:'Confirm ledger reversal'}).click();
  phase('reverse-result');
  await expect(reverser.getByText('Reversed in the ledger. No refund sent.',{exact:true})).toBeVisible();
  await admitted(reverser,ledger());
  await balance(reverser,'Currently recorded','KWD 0.000');await balance(reverser,'Remaining balance','KWD 1.234');
  await expect(reverser.getByRole('region',{name:'Recorded receipts'}).getByRole('listitem')).toHaveCount(1);
  await expect(reverser.getByRole('heading',{name:reference,exact:true})).toBeVisible();
  await expect(reverser.getByRole('form',{name:'Reverse this recorded payment'})).toHaveCount(0);
  phase('staff-check');
  await reverser.getByRole('link',{name:'Review receipt status',exact:true}).click();
  const status=reverser.getByRole('region',{name:'Current reversal status'});
  await expect(status.getByText(reference,{exact:true})).toBeVisible();
  await expect(status.getByText('Reversed in the ledger.',{exact:true})).toBeVisible();
  await expect(status.getByText('not a confirmation of any earlier attempt',{exact:false})).toBeVisible();
  await expect(reverser.getByRole('form',{name:'Reverse this recorded payment'})).toHaveCount(0);
  phase('family-reversed');
  await familyStatus(guardian,reference,'Reversed','KWD 1.234');
  phase('final-controls');
  await noFamilyReceipts(guardian,family(cedar,sibling),'KWD 0.700');
  await noFamilyReceipts(peer,family(cedar,peerInvoice),'KWD 0.900');
  await noFamilyReceipts(peer,family(willow,primary),'GBP 8.00');
  await denied(peer,family(),reference);await denied(guardian,family(willow,primary),reference);
 }finally{await Promise.all([a.close(),b.close(),f.close(),p.close()]);}
});

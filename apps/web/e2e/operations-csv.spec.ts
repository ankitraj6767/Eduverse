import {expect,test,type Download,type Page} from '@playwright/test';

const full='45d73f45-42dc-4344-98c8-2d0a084c90df',limited='d4f9f256-af12-4d9d-9d29-2b7b83544f91',
  empty='a212503c-c7e1-405f-ae3b-551a434d1294',disabled='f07d74e1-489b-4fdb-bcb5-3851db6cae63',
  denied='3a24c6d8-32dc-42d0-b18b-d85e23aa367e';
const today='2026-11-28',history='2026-10-30';
const overview=(school:string)=>'/workspace/'+school+'/operations';
const csv=(school:string,day=today)=>overview(school)+'/overview.csv?day='+day;
const fixtureStats='http://127.0.0.1:8024/health/school-operations';
const intent={
  accept:'text/csv','x-eduverse-operations-download':'1','sec-fetch-site':'same-origin','sec-fetch-mode':'same-origin',
};
const fileName='eduverse-operations-summary.csv';
const header='date_basis,school_local_date,section,indicator,count';
type Call={tenant:string;operation:string;day:string|null};

async function contents(download:Download){
  const stream=await download.createReadStream();
  const chunks:Buffer[]=[];
  for await(const chunk of stream)chunks.push(Buffer.from(chunk));
  return Buffer.concat(chunks).toString('utf8');
}
async function clickExport(page:Page,school:string,day:string){
  const path=csv(school,day);
  const outcome=page.waitForResponse(reply=>new URL(reply.url()).pathname+new URL(reply.url()).search===path);
  const file=page.waitForEvent('download');
  await page.getByRole('button',{name:'Download summary CSV',exact:true}).click();
  const [response,download]=await Promise.all([outcome,file]);
  expect(response.status()).toBe(200);
  expect(response.headers()['cache-control']).toContain('no-store');
  expect(response.headers()['x-content-type-options']).toBe('nosniff');
  expect(response.headers()['content-disposition']).toBe('attachment; filename="'+fileName+'"');
  expect(response.headers()['content-type']).toBe('text/csv; charset=utf-8');
  expect(download.suggestedFilename()).toBe(fileName);
  return (await contents(download)).split('\r\n');
}

test('explicit private CSV preserves historical attendance, current totals and hidden versus zero',async({page,request})=>{
  test.setTimeout(120_000);
  const stats=async()=>((await(await request.get(fixtureStats)).json()) as Call[]).filter(call=>call.operation==='overview.csv');
  const baseline=(await stats()).length;
  const upstream=async()=>(await stats()).slice(baseline);
  const browserCsv:string[]=[];
  page.on('request',item=>{
    if(new URL(item.url()).pathname.endsWith('/operations/overview.csv'))browserCsv.push(item.url());
  });
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
  await page.goto(overview(full));
  await expect(page.getByRole('button',{name:'Download summary CSV'})).toBeEnabled();
  await page.getByLabel('School-local attendance day').fill(history);
  await page.getByRole('button',{name:'Show attendance'}).click();
  await expect(page.getByLabel('School-local attendance day')).toHaveValue(history);
  await expect(page.getByRole('region',{name:'Attendance'}).locator('dd')).toHaveText(['0','0','0','0','0']);
  await page.getByRole('button',{name:'Download summary CSV'}).hover();
  expect(browserCsv).toEqual([]);
  expect(await upstream()).toEqual([]);

  const withoutIntent={'sec-fetch-site':'same-origin','sec-fetch-mode':'same-origin',accept:'text/csv'};
  const deniedCases: [string,Record<string,string>,number][]=[
    [csv(full,history),withoutIntent,403],
    [csv(full,history),{...intent,'sec-purpose':'prefetch'},403],
    [csv(full,history),{...intent,'sec-fetch-site':'cross-site'},403],
    [csv(full,'2025-02-29'),intent,400],
    [csv(full,'2026-11-29'),intent,400],
    [csv(full,history)+'&day='+today,intent,400],
    [csv(full,history)+'&source=other',intent,400],
    [csv(disabled),intent,404],
    [csv(denied),intent,404],
  ];
  for(const [path,headers,status] of deniedCases){
    const reply=await page.request.get(path,{headers});
    expect(reply.status(),path).toBe(status);
    expect(reply.headers()['cache-control']).toContain('no-store');
    expect(reply.headers()['content-disposition']).toBeUndefined();
  }
  expect(await upstream()).toEqual([]);

  const dated=await clickExport(page,full,history);
  expect(dated[0]).toBe(header);
  expect(dated.filter(row=>row.includes(',attendance,'))).toEqual(
    ['marked','present','late','absent','excused'].map(indicator=>'attendance_day,'+history+',attendance,'+indicator+',0'),
  );
  expect(dated).toContain('current_school_day,'+today+',learners,rostered,110');
  expect(dated).toContain('current_school_day,'+today+',library_inventory,physical_copies,500');
  expect(dated).not.toContain('current_school_day,'+history+',learners,rostered,110');

  await page.goto(overview(limited));
  await expect(page.getByRole('form',{name:'Choose attendance date'})).toHaveCount(0);
  expect(await clickExport(page,limited,today)).toEqual([header,'current_school_day,'+today+',admissions,cases,0','']);
  await page.goto(overview(empty));
  await expect(page.getByRole('heading',{name:'No summaries available'})).toBeVisible();
  await expect(page.getByRole('button',{name:'Download summary CSV'})).toHaveCount(0);
  await page.goto(overview(full)+'?day=invalid');
  await expect(page.getByRole('alert').filter({hasText:'No totals are shown'})).toBeVisible();
  await expect(page.getByRole('button',{name:'Download summary CSV'})).toHaveCount(0);
  expect(browserCsv.map(value=>new URL(value).pathname+new URL(value).search)).toEqual([csv(full,history),csv(limited)]);
  expect(await upstream()).toEqual([
    {tenant:full,operation:'overview.csv',day:history},
    {tenant:limited,operation:'overview.csv',day:today},
  ]);
});

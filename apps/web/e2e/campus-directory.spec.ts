import {expect,test,type Page} from '@playwright/test';

const id=(n:number)=>'c07f6910-0c06-44e1-a973-'+String(n).padStart(12,'0');
const both=id(100),reader=id(101),writer=id(102),off=id(103),noGrant=id(104);
const base=(school:string)=>'/workspace/'+school+'/campuses';
const exact=(school:string,record:string)=>base(school)+'/'+record;
const health='http://127.0.0.1:8024/health/campus-directory';
type Call={school:string;selected?:string;operation?:string;method:string;path:string;query:string;body?:Record<string,unknown>};
test.describe.configure({mode:'serial',timeout:120_000});

async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function confirm(page:Page,name:string){
  const form=page.getByRole('form',{name,exact:true});
  await expect(form.getByRole('button',{name,exact:true})).toBeDisabled();
  await form.getByRole('checkbox').check();
  await form.getByRole('button',{name,exact:true}).click();
  return form;
}

test('current reader pages exact tenant rows; create-only manager never loads existing catalogue or exact rows',async({page,request})=>{
  await signIn(page);
  await page.goto('/workspace/'+both);
  await page.getByRole('link',{name:'Campus directory',exact:true}).click();
  await expect(page.getByRole('heading',{name:'Campus directory',exact:true})).toBeVisible();
  await expect(page.getByText('SITE_31 · Fictional Site 31',{exact:true})).toHaveCount(0);
  await page.getByRole('link',{name:'Next campus page'}).click();
  await expect(page).toHaveURL(new RegExp('after='+id(30)+'$'));
  await expect(page.getByRole('link',{name:'SITE_31 · Fictional Site 31'})).toBeVisible();
  await expect(page.getByRole('link',{name:'SITE_1 · Fictional Site 1',exact:true})).toHaveCount(0);
  expect((await page.goto(base(both)+'?after='+id(30)+'&after='+id(29)))?.status()).toBe(404);

  const privatePage=await page.goto(base(reader));
  expect(privatePage?.headers()['cache-control']).toContain('no-store');
  expect(privatePage?.headers()['x-robots-tag']).toContain('noindex');
  await expect(page.getByRole('heading',{name:'Create a campus entry'})).toHaveCount(0);
  await page.getByRole('link',{name:'READ_SITE · Fictional Read Site'}).click();
  await expect(page.getByRole('heading',{name:'Fictional Read Site'})).toBeVisible();
  await expect(page.getByRole('button',{name:'Review campus label'})).toHaveCount(0);
  expect((await page.goto(exact(reader,id(1))))?.status()).toBe(404);
  for(const school of [off,noGrant])expect((await page.goto(base(school)))?.status()).toBe(404);

  await page.goto(base(writer));
  await expect(page.getByText('cannot view existing campus records')).toBeVisible();
  await expect(page.getByText('Hidden Existing Writer Site')).toHaveCount(0);
  await page.getByRole('textbox',{name:'Campus code'}).fill('  demo_east  ');
  await page.getByRole('textbox',{name:'Campus label'}).fill('  Fictional East  ');
  await page.getByRole('button',{name:'Review new campus'}).click();
  await expect(page.getByRole('form',{name:'Create reviewed campus'})).toContainText('DEMO_EAST');
  await expect((await (await request.get(health)).json() as Call[]).filter(item=>item.school===writer&&item.method==='POST')).toEqual([]);
  const result=await confirm(page,'Create reviewed campus');
  await expect(result.getByRole('status')).toContainText('Campus directory entry created.');
  await expect(result).toContainText('Revision 0');
  const receipt=(await (await request.get(health)).json() as Call[]).find(item=>item.school===writer&&item.method==='POST');
  expect(receipt?.body).toEqual({code:'DEMO_EAST',label:'Fictional East'});
  expect((await page.goto(exact(writer,id(41))))?.status()).toBe(404);
  const trace=await (await request.get(health)).json() as Call[];
  expect(trace.filter(item=>item.school===writer&&item.method==='GET').every(item=>item.selected==='capabilities')).toBe(true);
  expect(trace.filter(item=>item.school===noGrant)).toEqual([]);
});

test('guide independent read and manage through verified no-op, exact rename and terminal non-reusable retirement',async({page,request})=>{
  await signIn(page);
  await page.goto(exact(both,id(2)));
  await page.getByRole('button',{name:'Review campus label'}).click();
  let result=await confirm(page,'Save reviewed campus label');
  await expect(result.getByRole('status')).toContainText('No change.');
  await result.getByRole('link',{name:'Reload this campus'}).click();
  await page.getByRole('textbox',{name:'Campus label'}).fill('Fictional Renamed Site');
  await page.getByRole('button',{name:'Review campus label'}).click();
  result=await confirm(page,'Save reviewed campus label');
  await expect(result.getByRole('status')).toContainText('Campus label updated.');
  await result.getByRole('link',{name:'Reload this campus'}).click();
  await expect(page.getByRole('heading',{name:'Fictional Renamed Site'})).toBeVisible();
  await page.getByRole('button',{name:'Review campus retirement'}).click();
  const retirement=page.getByRole('form',{name:'Retire reviewed campus'});
  await expect(retirement).toContainText('Site');await expect(retirement).toContainText('revision 1');
  await expect(retirement).toContainText('Retirement cannot be undone.');
  result=await confirm(page,'Retire reviewed campus');
  await expect(result.getByRole('status')).toContainText('Its code remains reserved.');
  await result.getByRole('link',{name:'Reload this campus'}).click();
  await expect(page.getByText('Retirement is permanent.')).toBeVisible();
  await expect(page.getByRole('button',{name:'Review campus label'})).toHaveCount(0);
  await page.goto(base(both));
  await page.getByRole('textbox',{name:'Campus code'}).fill('site_2');
  await page.getByRole('textbox',{name:'Campus label'}).fill('Fictional Replacement');
  await page.getByRole('button',{name:'Review new campus'}).click();
  result=await confirm(page,'Create reviewed campus');
  await expect(result.getByRole('alert')).toContainText('may already be reserved');
  expect((await (await request.get(health)).json() as Call[]).filter(item=>item.selected===id(2)&&item.method==='PUT')
    .map(item=>[item.operation,item.body])).toEqual([
    ['label',{label:'Fictional Site 2',expectedRevision:0}],
    ['label',{label:'Fictional Renamed Site',expectedRevision:0}],
    ['retirement',{expectedRevision:1}],
  ]);
});

test('does not mutate after scoped revision change or loss of exact live manage permission',async({page,request})=>{
  await signIn(page);
  await page.goto(exact(both,id(3)));
  await page.getByRole('button',{name:'Review campus retirement'}).click();
  expect((await request.post(health+'/advance-stale')).ok()).toBe(true);
  const stale=await confirm(page,'Retire reviewed campus');
  await expect(stale.getByRole('alert')).toContainText('school or campus review changed');
  await expect(stale.getByRole('button',{name:'Retire reviewed campus'})).toBeDisabled();
  await page.goto(exact(both,id(4)));
  await page.getByRole('button',{name:'Review campus retirement'}).click();
  expect((await request.post(health+'/revoke-manage')).ok()).toBe(true);
  try{
    const denied=await confirm(page,'Retire reviewed campus');
    await expect(denied.getByRole('alert')).toContainText('operation is no longer available');
    await expect(denied.getByRole('button',{name:'Retire reviewed campus'})).toBeDisabled();
    const trace=await (await request.get(health)).json() as Call[];
    expect(trace.filter(item=>[id(3),id(4)].includes(item.selected??'')&&item.method==='PUT')).toEqual([]);
  }finally{await request.post(health+'/restore-manage');}
});

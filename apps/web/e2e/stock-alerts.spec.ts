import {expect,test,type Page} from '@playwright/test';
const full='ed5045af-60ec-4b24-b296-368de3db9db7',reader='f749bb4c-9f7e-46ea-8454-acf1bf8a5172',manager='d6baf5b3-8c87-49ba-b62c-8c2974b3a4c3',
  stockOnly='1ead261d-5956-49a1-bc15-1018bf528027',off='c75067a7-5bf7-491f-99e8-88b9bce18219';
const item='14931ee5-6d39-4aec-915f-0c1e9214b67e',retired='16c2cc69-11da-40cd-b3a2-3f271d4c1b53';
const space=(school:string)=>'/workspace/'+school;
const alerts=(school:string,id?:string)=>space(school)+'/stock-alerts'+(id?'/'+id:'');
const stats='http://127.0.0.1:8024/health/stock-alerts';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('only alert readers can open the live low-stock keyset; navigation performs capability check only',async({page,request})=>{
  await signIn(page);
  for(const school of [stockOnly,off]){
    await page.goto(space(school));
    await expect(page.getByRole('link',{name:'Internal low-stock alerts',exact:true})).toHaveCount(0);
    expect((await page.goto(alerts(school)))?.status()).toBe(404);
  }
  await page.goto(space(full));
  const entry=page.getByRole('link',{name:'Internal low-stock alerts',exact:true});
  await expect(entry).toBeVisible();
  const before=(await(await request.get(stats)).json()).filter(({tenant}:{tenant:string})=>tenant===full);
  // The fixture now records the ordinary stock-register navigation capability as well.
  // Neither capability check may enumerate items or movement history.
  expect(before.map(({resource}:{resource:string})=>resource).sort()).toEqual(['capabilities','low-stock/capabilities']);
  await entry.click();
  await page.getByRole('link',{name:'Configure cutoff for FIX-ZERO'}).click();
  await expect(page.getByRole('heading',{name:'Exact low-stock cutoff'})).toBeVisible();
  expect((await page.goto(alerts(reader,item)))?.status()).toBe(404);
  expect((await page.goto(alerts(reader)))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('heading',{name:'Fictional first low item'})).toBeVisible();
  await expect(page.getByRole('link',{name:'Configure cutoff for FIX-ZERO'})).toHaveCount(0);
  await page.getByRole('link',{name:'Next page',exact:true}).click();
  await expect(page.getByRole('heading',{name:'Fictional paged item 22'})).toBeVisible();
  await expect(page.getByRole('heading',{name:'Fictional first low item'})).toHaveCount(0);
});
test('manage-only can review a known item cutoff without stock disclosure; zero, disable, and stale/retired decisions differ',async({page,context,request})=>{
  await signIn(page);
  await page.goto(alerts(manager));
  await expect(page.getByRole('heading',{name:'Items at or below their cutoff'})).toHaveCount(0);
  await page.getByLabel('Known stock item ID').fill(item);
  await page.getByRole('button',{name:'Open exact configuration'}).click();
  await expect(page.getByText('Cutoff: 5. Revision 1.')).toBeVisible();
  await expect(page.getByText('Fictional first low item',{exact:false})).toHaveCount(0);
  await expect(page.getByText('On hand',{exact:true})).toHaveCount(0);
  const other=await context.newPage();
  await other.goto(alerts(manager,item));
  const form=(target:Page)=>target.getByRole('form',{name:'Review exact low-stock threshold'});
  const choice=(target:Page)=>form(target).getByRole('combobox',{name:/Threshold action/});
  await choice(other).selectOption('disable');
  await form(other).getByRole('checkbox').check();
  await choice(page).selectOption('set');
  await form(page).getByLabel('Cutoff (whole units)').fill('0');
  await expect(form(page).getByRole('button',{name:'Save reviewed cutoff'})).toBeDisabled();
  await form(page).getByRole('checkbox').check();
  await form(page).getByRole('button',{name:'Save reviewed cutoff'}).click();
  await expect(page.getByText('Cutoff: 0. Revision 2.')).toBeVisible();
  await form(other).getByRole('button',{name:'Disable reviewed cutoff'}).click();
  await expect(form(other).getByRole('alert')).toContainText('threshold revision changed');
  await other.close();
  await choice(page).selectOption('disable');
  await form(page).getByRole('checkbox').check();
  await form(page).getByRole('button',{name:'Disable reviewed cutoff'}).click();
  await expect(page.getByText('No active cutoff. Revision 3.')).toBeVisible();
  await page.goto(alerts(manager,retired));
  await choice(page).selectOption('disable');
  await form(page).getByRole('checkbox').check();
  await form(page).getByRole('button',{name:'Disable reviewed cutoff'}).click();
  await expect(form(page).getByRole('alert')).toContainText('retired');
  const calls=(await(await request.get(stats)).json()).filter(({tenant}:{tenant:string})=>tenant===manager);
  expect(calls.every(({resource}:{resource:string})=>resource==='low-stock/capabilities'||resource.endsWith('/low-stock-threshold'))).toBeTruthy();
  expect(calls.filter(({method}:{method:string})=>method==='PUT').map(({itemId,input}:{itemId:string;input:{threshold:number|null;expectedRevision:number}})=>
    [itemId,input.threshold,input.expectedRevision])).toEqual([[item,0,1],[item,null,2],[retired,null,1]]);
});

test('dual-read alert staff open the same item movement history only on explicit click',async({page,request})=>{
  await signIn(page);
  const seen=async()=>await(await request.get(stats)).json() as Array<{tenant:string;resource:string;method:string;query?:Record<string,string>}>;
  const start=(await seen()).length;
  expect((await page.goto(alerts(full)))?.headers()['cache-control']).toContain('no-store');
  const action=page.getByRole('link',{name:'Review movement history for FIX-ZERO',exact:true});
  // Wait for the normal page before asking for the new entry; the baseline must fail on this assertion.
  await expect(page.getByRole('heading',{name:'Fictional first low item'})).toBeVisible();
  await expect(action).toBeVisible({timeout:5_000});
  const href=(await action.getAttribute('href'))!;
  const destination=new URL(href,'https://unused.invalid');
  expect(destination.pathname).toBe(space(full)+'/inventory-stock');
  expect([...destination.searchParams.keys()]).toEqual(['selection']);
  expect(href).not.toContain(item);
  expect((await seen()).slice(start).filter(x=>x.tenant===full).map(x=>x.resource)).toEqual([
    'low-stock/capabilities','low-stock','capabilities',
  ]);
  const response=page.waitForResponse(r=>r.request().isNavigationRequest()&&r.url().includes(href));
  await action.click();
  expect((await response).headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('heading',{name:'Movement history',exact:true})).toBeVisible();
  await expect(page.getByText('Fictional first low item (FIX-ZERO)',{exact:true})).toBeVisible();
  await expect(page.getByText('Balance: 4 → 0 · Revision 2')).toBeVisible();
  await expect(page.getByRole('button',{name:'Confirm change'})).toHaveCount(0);
  const trace=(await seen()).slice(start).filter(x=>x.tenant===full).slice(3);
  expect(trace.map(({resource,method})=>[resource,method])).toEqual([
    ['capabilities','GET'],['capabilities','GET'],['items/'+item,'GET'],
    ['capabilities','GET'],['capabilities','GET'],['items/'+item+'/movements','GET'],
    ['capabilities','GET'],['capabilities','GET'],
  ]);
  expect(trace[5]?.query).toEqual({after:'0',limit:'25'});

  for(const school of [reader,'bac44569-1537-422e-86b5-7ea544a0cc5b']){
    const before=(await seen()).length;
    await page.goto(alerts(school));
    await expect(page.getByRole('heading',{name:'Fictional first low item'})).toBeVisible();
    await expect(page.getByRole('link',{name:/Review movement history/})).toHaveCount(0);
    const reads=(await seen()).slice(before).filter(x=>x.tenant===school);
    expect(reads.map(x=>x.resource)).toEqual(school===reader?
      ['low-stock/capabilities','low-stock']:['low-stock/capabilities','low-stock','capabilities']);
    expect((await page.goto(href.replace(space(full),space(school))))?.status()).toBe(404);
    expect((await seen()).slice(before).some(x=>x.tenant===school&&x.resource.startsWith('items'))).toBe(false);
  }
});

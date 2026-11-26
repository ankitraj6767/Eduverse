import {expect,test,type Page} from '@playwright/test';

const school='/workspace/9339af71-6934-421c-a8d8-889b5c1db7c8';
const reader='/workspace/2714133b-fc5a-4ac3-8e29-223f3c6b52a2';
const disabled='/workspace/99077a59-1ff6-4db4-ae26-4c769dd182dc';
const base='/transport-routes';
const stats='http://127.0.0.1:8024/health/transport-staff';
test.describe.configure({timeout:120_000});
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('transport module and separate grants protect private route planning and reader projection',async({page})=>{
  await login(page);
  await page.goto(disabled);
  await expect(page.getByRole('link',{name:'Staff transport routes'})).toHaveCount(0);
  expect((await page.goto(disabled+base))?.status()).toBe(404);
  await page.goto(reader);
  await page.getByRole('link',{name:'Staff transport routes'}).click();
  await expect(page.getByText('Your account can view published routes only.')).toBeVisible();
  await expect(page.getByRole('form',{name:'Create route draft'})).toHaveCount(0);
  await page.getByRole('link',{name:'Published reader route'}).click();
  await expect(page.getByRole('heading',{name:'1. Synthetic gate'})).toBeVisible();
  await expect(page.getByText('07:10',{exact:true})).toBeVisible();
  await expect(page.getByText('Not scheduled',{exact:false})).toBeVisible();
  await expect(page.getByRole('form',{name:'Review route archival'})).toHaveCount(0);
  await expect(page.getByText('Edit stop 1',{exact:true})).toHaveCount(0);
});
test('manager drafts and edits exact local stops, rejects stale confirmation, publishes and archives without removing assignments',async({page,context,request})=>{
  await login(page);
  await page.setViewportSize({width:320,height:820});
  await page.goto(school+base);
  await page.getByLabel('Route code').fill('route_01');
  await page.getByLabel('Route label',{exact:true}).fill('Fictional route plan');
  await page.getByRole('button',{name:'Create private route draft'}).click();
  await page.getByRole('link',{name:'Open route draft'}).click();
  await expect(page.getByRole('heading',{name:'Fictional route plan',level:1})).toBeVisible();
  const exact=page.url();
  await expect(page.getByText('ROUTE_01',{exact:false})).toBeVisible();
  await expect(page.getByText('Asia/Kolkata',{exact:false})).toBeVisible();
  await expect(page.getByRole('form',{name:'Review route publication'})).toHaveCount(0);

  const append=page.getByRole('form',{name:'Append route stop'});
  await append.getByLabel('Stop label').fill('Fictional first stop');
  await append.getByRole('button',{name:'Append stop'}).click();
  await expect(append.getByRole('alert')).toContainText('at least one');
  await append.getByLabel('Pickup time (school local)').fill('07:20');
  await append.getByRole('button',{name:'Append stop'}).click();
  await expect(page.getByRole('heading',{name:'1. Fictional first stop'})).toBeVisible();
  await append.getByLabel('Stop label').fill('Fictional second stop');
  await append.getByLabel('Drop-off time (school local)').fill('16:20');
  await append.getByRole('button',{name:'Append stop'}).click();
  await expect(page.getByRole('heading',{name:'2. Fictional second stop'})).toBeVisible();
  expect(await page.content()).not.toContain('never-expose-transport-identity');
  expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(320);

  const publication=page.getByRole('form',{name:'Review route publication'});
  await publication.getByLabel('I reviewed this exact route, ordered stops').check();
  const stale=await context.newPage();
  expect((await stale.goto(exact))?.headers()['cache-control']).toContain('no-store');
  const stalePub=stale.getByRole('form',{name:'Review route publication'});
  await stalePub.getByLabel('I reviewed this exact route, ordered stops').check();
  await page.getByText('Edit stop 1',{exact:true}).click();
  const stop=page.getByRole('form',{name:'Edit stop 1'});
  await stop.getByLabel('Saved stop label').fill('Revised first stop');
  await stop.getByLabel('Saved pickup time (school local)').fill('07:25');
  await stop.getByRole('button',{name:'Save stop 1'}).click();
  await expect(page.getByRole('heading',{name:'1. Revised first stop'})).toBeVisible();
  await expect(page.getByRole('heading',{name:'2. Fictional second stop'})).toBeVisible();
  await expect(publication.getByRole('button',{name:'Publish route',exact:true})).toBeDisabled();
  await stalePub.getByRole('button',{name:'Publish route',exact:true}).click();
  await expect(stalePub.getByRole('alert')).toContainText('route changed');
  await stale.close();

  await page.getByText('Rename route draft',{exact:true}).click();
  const rename=page.getByRole('form',{name:'Rename route draft'});
  await rename.getByLabel('New route label').fill('Revised fictional route plan');
  await rename.getByRole('button',{name:'Save route label'}).click();
  await expect(page.getByRole('heading',{name:'Revised fictional route plan',level:1})).toBeVisible();
  await publication.getByLabel('I reviewed this exact route, ordered stops').check();
  await publication.getByRole('button',{name:'Publish route',exact:true}).click();
  await expect(page.getByText('Published · stops frozen')).toBeVisible();
  await expect(page.getByText('Edit stop 1',{exact:true})).toHaveCount(0);
  const archive=page.getByRole('form',{name:'Review route archival'});
  await archive.getByLabel('I reviewed this exact route. Archive it permanently.').check();
  await archive.getByRole('button',{name:'Archive route permanently'}).click();
  await expect(archive.getByRole('alert')).toContainText('may still have active assignments');
  const states=async()=>(await (await request.get(stats)).json()) as {id:string;state:string;revision:number}[];
  const id=new URL(exact).pathname.split('/').at(-1);
  expect((await states()).filter((row)=>row.id===id).map(({state})=>state)).toEqual(['PUBLISHED']);
  try {
    await request.post(stats,{data:{blocked:false}});
    await expect(archive.getByRole('link',{name:'Reload route to review latest values'})).toBeVisible();
    await page.reload();
    await expect(archive).toBeVisible();
    const reviewed = archive.getByLabel('I reviewed this exact route. Archive it permanently.');
    await expect(reviewed).not.toBeChecked();
    await reviewed.check();
    await expect(archive.getByRole('button',{name:'Archive route permanently'})).toBeEnabled();
    await archive.getByRole('button',{name:'Archive route permanently'}).click();
    await expect(page.getByText('Archived permanently',{exact:false})).toBeVisible();
    await expect(archive).toHaveCount(0);
  }finally{await request.post(stats,{data:{blocked:true}});}
  expect((await states()).filter((row)=>row.id===id).map(({state,revision})=>[state,revision]))
    .toEqual([['PUBLISHED',4],['ARCHIVED',5]]);
});

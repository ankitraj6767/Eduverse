import {expect,test,type Page} from '@playwright/test';
const id={manager:'4dfa1980-5863-4bca-b40c-62832161f23d',reader:'dc05d238-eaee-4e5f-879e-2d75619432fe',
  writer:'912bfd04-dde5-4f68-8b69-3af11367d405',disabled:'ec6d27bc-4401-4b08-8633-dd044140da63'};
const scope=(user:keyof typeof id)=>'/workspace/'+id[user];
const inventory=(user:keyof typeof id)=>scope(user)+'/hostel-inventory';
const building='/98860f5e-978f-4196-8f8f-6fb4826ecbbe', room='/7ba31d41-22c5-42a7-8806-629b53fe7beb';
const bed='/ba932ea2-df27-4291-945e-02d5d8621672', inactive='/c089d38f-caf6-4480-ac74-d78afff60a1a';
const sibling='/fd000000-7195-4c2c-8934-000000000000', hidden='?includeInactive=true';
const stats='http://127.0.0.1:8024/health/staff-hostel-inventory';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('module-gated workspace keeps independent grants, active paging, and exact private ancestry',async({page,request})=>{
  await signIn(page);
  await page.goto(scope('disabled'));
  await expect(page.getByRole('link',{name:'Hostel inventory',exact:true})).toHaveCount(0);
  expect((await page.goto(inventory('disabled')))?.status()).toBe(404);
  await page.goto(scope('reader'));
  await page.getByRole('link',{name:'Hostel inventory',exact:true}).click();
  await expect(page.getByRole('link',{name:'Fictional North Hostel'})).toBeVisible();
  await expect(page.getByRole('link',{name:'Fictional closed wing'})).toHaveCount(0);
  await expect(page.getByRole('link',{name:'Review inactive inventory'})).toHaveCount(0);
  await expect(page.getByRole('button',{name:'Create active building'})).toHaveCount(0);
  await page.getByRole('link',{name:'Next page'}).click();
  await expect(page.getByRole('link',{name:'Fictional annex 25'})).toBeVisible();
  await expect(page.getByRole('link',{name:'Fictional North Hostel'})).toHaveCount(0);
  expect((await page.goto(inventory('reader')+hidden))?.status()).toBe(404);
  expect((await page.goto(inventory('reader')+sibling+room+bed))?.status()).toBe(404);
  expect((await page.goto(inventory('reader')+building+room+bed))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('heading',{name:'Bed BED-01'})).toBeVisible();
  await expect(page.getByRole('region',{name:'Update bed'})).toHaveCount(0);

  await page.goto(scope('writer'));
  await page.getByRole('link',{name:'Hostel inventory',exact:true}).click();
  await expect(page.getByText('Your current access does not include browsing existing inventory.',{exact:false})).toBeVisible();
  const add=page.getByRole('region',{name:'Add building'});
  await expect(add.getByRole('button',{name:'Create active building'})).toBeDisabled();
  await add.getByLabel('Building code').fill('WRITER-01');
  await add.getByLabel('Display label').fill('Fictional writer’s building');
  await add.getByRole('checkbox').check();
  await add.getByRole('button',{name:'Create active building'}).click();
  await expect(add.getByRole('status')).toContainText('Active building created');
  expect((await page.goto(inventory('writer')+building))?.status()).toBe(404);
  const calls=await(await request.get(stats)).json() as {tenant:string;tail:string;method:string;includeInactive:string|null}[];
  expect(calls.filter(call=>call.tenant===id.writer&&call.tail!=='inventory-capabilities').map(call=>call.method+':'+call.tail)).toEqual(['POST:buildings']);
  expect(calls.filter(call=>call.tenant===id.reader&&call.includeInactive==='true')).toEqual([]);
});
test('scoped manager creates an exact room and bed, rejects stale revision and separates inactive review',async({page,context,browser,request,baseURL})=>{
  await signIn(page);
  const callsBefore=(await(await request.get(stats)).json() as unknown[]).length;
  await page.goto(inventory('manager'));
  expect((await page.goto(inventory('manager')+inactive))?.status()).toBe(404);
  await page.goto(inventory('manager')+hidden);
  await expect(page.getByRole('link',{name:'Fictional closed wing'})).toBeVisible();
  await page.goto(inventory('manager')+building);
  // Same authenticated route as the manager, with React handlers unavailable.
  const preHydration=await browser.newContext({baseURL,storageState:await context.storageState(),javaScriptEnabled:false});
  try{
    const html=await preHydration.newPage();
    await html.goto(page.url());
    const serverRoom=html.getByRole('region',{name:'Add room'});
    await expect(serverRoom.getByLabel('Room code')).toBeVisible();
    await expect(serverRoom.getByLabel('Room code')).toBeDisabled();
    await expect(serverRoom.getByRole('checkbox')).toBeDisabled();
    await expect(serverRoom.getByRole('checkbox')).not.toBeChecked();
    await expect(serverRoom.getByRole('button',{name:'Create active room'})).toBeDisabled();
  }finally{await preHydration.close();}
  const add=page.getByRole('region',{name:'Add room'});
  await expect(add.getByLabel('Room code')).toBeEnabled();
  await expect(add.getByRole('button',{name:'Create active room'})).toBeDisabled();
  await add.getByLabel('Room code').fill('EAST-02');
  await add.getByLabel('Display label').fill('Fictional new room');
  await add.getByLabel('Floor label').fill('Floor 2');
  await add.getByLabel('Bed capacity').fill('2');
  await add.getByRole('checkbox').check();
  await expect(add.getByRole('button',{name:'Create active room'})).toBeEnabled();
  await add.getByRole('button',{name:'Create active room'}).click();
  await expect(add.getByRole('status')).toContainText('Active room created');
  await page.getByRole('link',{name:'Fictional new room'}).click();
  await expect(page.getByText('Floor: Floor 2 · Bed capacity: 2',{exact:true})).toBeVisible();
  const createdRoomId=new URL(page.url()).pathname.split('/').at(-1);
  expect(createdRoomId).toMatch(/^[a-f0-9-]{36}$/);
  const addBed=page.getByRole('region',{name:'Add bed'});
  await addBed.getByLabel('Bed code').fill('B-02');
  await addBed.getByRole('checkbox').check();
  await addBed.getByRole('button',{name:'Create active bed'}).click();
  await page.getByRole('link',{name:'Bed B-02'}).click();
  await expect(page.getByRole('heading',{name:'Bed B-02'})).toBeVisible();

  const exact=inventory('manager')+building+room;
  await page.goto(exact);
  const update=page.getByRole('region',{name:'Update room'});
  await expect(update.getByLabel('Status')).toHaveCount(0);
  await update.getByRole('link',{name:'Review status changes for this room'}).click();
  const old=await context.newPage();
  await old.goto(exact+hidden);
  const stale=old.getByRole('region',{name:'Update room'});
  await stale.getByLabel('Display label').fill('Stale fictional room label');
  await stale.getByRole('checkbox').check();
  await update.getByLabel('Status').selectOption('inactive');
  await update.getByRole('checkbox').check();
  await update.getByRole('button',{name:'Save reviewed details'}).click();
  await expect(page.getByText('Code ROOM-01 · Inactive',{exact:true})).toBeVisible();
  await expect(page.getByRole('region',{name:'Add bed'})).toHaveCount(0);
  expect((await page.goto(exact))?.status()).toBe(404);
  await stale.getByRole('button',{name:'Save reviewed details'}).click();
  await expect(stale.getByRole('alert')).toContainText('capacity or occupancy restriction');
  await old.close();
  await page.goto(exact+bed+hidden);
  await expect(page.getByText('Hidden by inactive parent',{exact:false})).toBeVisible();
  await expect(page.getByRole('region',{name:'Update bed'})).toHaveCount(0);
  const writes=(await(await request.get(stats)).json() as {tenant:string;tail:string;method:string}[])
    .slice(callsBefore).filter(call=>call.tenant===id.manager&&['POST','PUT'].includes(call.method));
  const roomsPath='buildings'+building+'/rooms';
  expect(writes.map(call=>call.method+':'+call.tail)).toEqual([
    'POST:'+roomsPath, 'POST:'+roomsPath+'/'+createdRoomId+'/beds', 'PUT:'+roomsPath+room,
  ]);
});

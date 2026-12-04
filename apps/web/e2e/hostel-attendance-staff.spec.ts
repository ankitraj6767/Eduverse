import {expect,test,type Page} from '@playwright/test';
const manager='4dfa1980-5863-4bca-b40c-62832161f23d',reader='22a7ce29-d884-42ed-ba14-bbb8afe46d9e',writer='725df820-3368-45f1-9f51-a6695d5f5aff';
const building='98860f5e-978f-4196-8f8f-6fb4826ecbbe',room='7ba31d41-22c5-42a7-8806-629b53fe7beb',wrong='f6644128-fb9b-4e40-afee-3825dc328dde';
const target='52450623-0fb7-4ddd-a35f-d0bf455a243b',second='b0d612fb-f4d9-4368-ad69-9b3a85900fa4';
const space=(school:string)=>'/workspace/'+school;
const call=(school:string,roomId=room)=>space(school)+'/hostel-attendance/'+building+'/'+roomId;
const stats='http://127.0.0.1:8024/health/hostel-roll-call';
test.describe.configure({timeout:120_000});
async function signIn(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
test('verified room entry, attendance-only read, prior-mark privacy, bounded history and receipt-only management',async({page,request})=>{
  await signIn(page);
  await page.goto(space(manager)+'/hostel-inventory/'+building+'/'+room);
  const open=page.getByRole('link',{name:'Open exact room attendance',exact:true});
  await expect(open).toBeVisible();
  const before=(await(await request.get(stats)).json()).filter(({tenant}:{tenant:string})=>tenant===manager);
  expect(before.map(({operation}:{operation:string})=>operation)).toEqual(['capabilities']);
  await open.click();
  await expect(page.getByRole('heading',{name:'Exact hostel room attendance'})).toBeVisible();
  expect((await page.goto(call(reader,wrong)))?.status()).toBe(404);
  expect((await page.goto(call(reader)))?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('link',{name:'Back to room inventory'})).toHaveCount(0);
  await expect(page.getByRole('button',{name:'Record reviewed mark'})).toHaveCount(0);
  await expect(page.getByText('Already marked on a prior allocation',{exact:true})).toBeVisible();
  await expect(page.getByText('The original room, bed and result are not shown.',{exact:false})).toBeVisible();
  await expect(page.getByText('HISTORICAL-01',{exact:false})).toHaveCount(0);
  await page.getByRole('link',{name:'Recorded history'}).click();
  const date=page.getByLabel('School-local date');
  await expect(date).toHaveAttribute('min','2026-10-28');
  await expect(date).toHaveAttribute('max','2026-11-27');
  await date.fill('2026-11-01');
  await page.getByRole('button',{name:'Show recorded marks'}).click();
  await expect(page.getByRole('heading',{name:'Bed HISTORICAL-01'})).toBeVisible();
  await expect(page.getByRole('heading',{name:'Bed NAMEDLESS-02'})).toHaveCount(0);
  await page.goto(call(reader)+'?mode=history&day=2026-10-27');
  await expect(page.getByRole('main').getByRole('alert')).toContainText('Choose a school-local date');

  expect((await page.goto(call(writer)+'?mode=history'))?.status()).toBe(404);
  await page.goto(call(writer));
  await expect(page.getByRole('link',{name:'Recorded history'})).toHaveCount(0);
  await expect(page.getByRole('heading',{name:'Current roll call by bed'})).toHaveCount(0);
  const form=page.getByRole('form',{name:'Mark a known exact allocation'});
  await form.getByLabel('Known allocation ID').fill(target);
  await form.getByRole('combobox',{name:/Attendance status/}).selectOption('ABSENT');
  await form.getByRole('checkbox').check();
  await form.getByRole('button',{name:'Record reviewed mark'}).click();
  await expect(form.getByText('Receipt:',{exact:false})).toBeVisible();
  await expect(page.getByText('NAMEDLESS-01',{exact:false})).toHaveCount(0);
  const records=(await(await request.get(stats)).json()).filter(({tenant,operation}:{tenant:string;operation:string})=>tenant===writer&&operation!=='capabilities');
  expect(records.map(({method}:{method:string})=>method)).toEqual(['PUT']);
});
test('one reviewed exact allocation/day is recorded, while clock changes and lost responses are never blindly retried',async({page,request})=>{
  await signIn(page);
  await page.goto(call(manager));
  const placed=page.getByRole('form',{name:'Mark attendance for bed NAMEDLESS-01'});
  await expect(page.getByRole('form',{name:'Mark attendance for bed NAMEDLESS-02'})).toHaveCount(0);
  await placed.getByRole('combobox',{name:/Attendance status/}).selectOption('PRESENT');
  await expect(placed.getByRole('button',{name:'Record reviewed mark'})).toBeDisabled();
  await placed.getByRole('checkbox').check();
  await placed.getByRole('button',{name:'Record reviewed mark'}).click();
  await expect(page.getByRole('listitem').filter({hasText:'Bed NAMEDLESS-01'}).getByText('Present',{exact:true})).toBeVisible();

  const affected=page.getByRole('form',{name:'Mark attendance for bed NAMEDLESS-03'});
  const review=async()=>{
    await affected.getByRole('combobox',{name:/Attendance status/}).selectOption('ABSENT');
    await affected.getByRole('checkbox').check();
  };
  await review();
  await request.post(stats,{data:{mode:'clock'}});
  await affected.getByRole('button',{name:'Record reviewed mark'}).click();
  await expect(affected.getByRole('alert')).toContainText('school day');
  await affected.getByRole('link',{name:'Refresh exact room roll call'}).click();
  await request.post(stats,{data:{mode:'lost'}});
  await review();
  await affected.getByRole('button',{name:'Record reviewed mark'}).click();
  await expect(affected.getByRole('alert')).toContainText('No automatic retry was made');
  const requestsFor=async(operation:string)=>(await(await request.get(stats)).json())
    .filter((event:{tenant:string;operation:string})=>event.tenant===manager&&event.operation===operation);
  const verification=page.getByRole('form',{name:'Verify the original hostel attendance operation'});
  expect(await requestsFor('verify-original')).toEqual([]);
  await expect(affected.getByRole('link',{name:'Refresh exact room roll call'})).toHaveCount(0);
  await expect(affected.getByRole('button',{name:'Record reviewed mark'})).toBeDisabled();

  await request.post(stats,{data:{mode:'verify-partial'}});
  await verification.getByRole('button',{name:'Verify original mark'}).click();
  await expect(verification.getByRole('alert')).toContainText('does not mean no mark was recorded');
  await expect(verification.getByText('Receipt:',{exact:false})).toHaveCount(0);
  await request.post(stats,{data:{mode:'verify-missing'}});
  await verification.getByRole('button',{name:'Retry only this verification'}).click();
  await expect.poll(async()=>(await requestsFor('verify-original')).length).toBe(2);
  await expect(verification.getByRole('alert')).toBeVisible();
  await expect(verification.getByRole('button',{name:'Retry only this verification'})).toBeEnabled();
  await request.post(stats,{data:{mode:'normal'}});
  await verification.getByRole('button',{name:'Retry only this verification'}).click();
  await expect(verification.getByRole('status')).toContainText('Original mark verified.');
  await expect(verification.getByRole('button')).toHaveCount(0);
  await expect(affected.getByRole('button',{name:'Record reviewed mark'})).toBeDisabled();
  expect(new URL(page.url()).search).toBe('');
  const writes=(await(await request.get(stats)).json()).filter(({method,tenant}:{method:string;tenant:string})=>method==='PUT'&&tenant===manager);
  expect(writes.map(({allocation,input}:{allocation:string;input:{status:string;expectedDay:string}})=>[allocation,input.status,input.expectedDay]))
    .toEqual([[target,'PRESENT','2026-11-27'],[second,'ABSENT','2026-11-27'],[second,'ABSENT','2026-11-27']]);
  expect(new Set(writes.map(({input}:{input:{operationId:string}})=>input.operationId)).size).toBe(3);
  const probes=await requestsFor('verify-original');
  expect(probes.map(({method,allocation,input}:{method:string;allocation:string;input:unknown})=>[method,allocation,input]))
    .toEqual(Array.from({length:3},()=>['POST',second,writes.at(-1).input]));
  await affected.getByRole('link',{name:'Refresh exact room roll call'}).click();
  await expect(page.getByRole('listitem').filter({hasText:'Bed NAMEDLESS-03'}).getByText('Absent',{exact:true})).toBeVisible();
  await request.post(stats,{data:{mode:'normal'}});
});

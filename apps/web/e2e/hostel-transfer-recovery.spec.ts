import {expect,test} from '@playwright/test';
const tenant='ae0730f0-d138-4c0e-aa3d-f95aa35c7891';
const student='bb94445d-9ef6-41db-9f94-d06856669ae6';
const source='988e7bb4-4fe8-4be3-b304-cad7a4451332';
const destination={
  buildingId:'ebcc1599-fb1a-4338-a6ba-3c79d626a190',
  roomId:'7ae4b8d1-0e41-499c-8be2-11524138942d',
  bedId:'aa090000-fc9d-4528-8ec0-000000000001',
};
const board='/workspace/'+tenant+'/students/'+student+'/hostel';
const stats='http://127.0.0.1:8024/health/staff-hostel-transfer';
type Event={event:string;method?:string;tenant?:string;student?:string;source?:string;input?:unknown};
test.describe.configure({timeout:120_000});
test('an unconfirmed Hostel transfer checks the still-active exact source without resending',async({page,request})=>{
  expect((await request.post(stats,{data:{unconfirmed:true}})).ok()).toBe(true);
  try{
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
    await page.goto(board);
    await page.getByRole('link',{name:'Review a room transfer',exact:true}).click();
    await page.getByRole('link',{name:'Review this transfer destination',exact:true}).click();
    const review=page.getByRole('form',{name:'Confirm exact hostel room transfer'});
    await expect(review).toContainText('Fictional Room 1 · B-01');
    await expect(review).toContainText('Fictional Room 2 · B-24');
    const submit=review.getByRole('button',{name:'Transfer to reviewed bed'});
    await expect(submit).toBeDisabled();
    await review.getByRole('checkbox').check();
    await submit.click();
    await expect(review.getByRole('alert')).toHaveText('The transfer is not confirmed. Check the current allocation without resending.');
    await expect(submit).toBeDisabled();
    const events=async()=>await (await request.get(stats)).json() as Event[];
    const before=await events();
    const posts=(rows:Event[])=>rows.filter(({event})=>event==='transfer-post');
    expect(posts(before)).toEqual([{event:'transfer-post',method:'POST',tenant,student,source,input:destination}]);
    await review.getByRole('link',{name:'Check the current allocation without resending'}).click();
    await expect(page.getByRole('status')).toHaveText('The original reviewed allocation is still active.');
    await expect(page.getByText('Fictional Elm Hall · Fictional Room 1 · B-01',{exact:true})).toBeVisible();
    await expect(page.getByText('Fictional Elm Hall · Fictional Room 2 · B-24',{exact:true})).toHaveCount(0);
    await expect(page.getByText(/No transfer was resent/)).toBeVisible();
    await expect(page.getByRole('form',{name:'Confirm exact hostel room transfer'})).toHaveCount(0);
    const after=await events();
    expect(after.slice(before.length)).toEqual([{event:'current-read',method:'GET',tenant,student,source}]);
    expect(posts(after)).toEqual(posts(before));
  }finally{
    await request.post(stats,{data:{unconfirmed:false}});
  }
});

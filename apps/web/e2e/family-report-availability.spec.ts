import {expect as standardExpect,test,type APIRequestContext,type Page} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});
const orchard='/workspace/4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const base=orchard+'/my-report-cards';
const selected=base+'?mode=children&child=f4140406-c255-4030-832e-9e09760a5dbc';
const fixture='http://127.0.0.1:8024/health/family-report-availability';
const patch=(request:APIRequestContext,mode:string,reset=false)=>request.post(fixture,{data:{mode,reset}});
const calls=async(request:APIRequestContext)=>(await(await request.get(fixture)).json()).calls;
const check=(page:Page)=>page.getByRole('button',{name:'Check report availability',exact:true});
async function signIn(page:Page,kind:'student'|'family'){
  await page.context().addCookies([{name:'fixture-'+kind,value:'enabled',domain:'127.0.0.1',path:'/authorize'}]);
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}

test('selected exact linked child check is deliberate and only neutral state is rendered',async({page,request})=>{
  await patch(request,'available',true);await signIn(page,'family');
  try{
    await page.goto(base);
    await expect(check(page)).toHaveCount(0);
    await page.getByRole('link',{name:'Choose a linked child',exact:true}).click();
    await expect(check(page)).toHaveCount(0);
    await page.getByRole('link',{name:'View reports for Synthetic Learner',exact:true}).click();
    await expect(check(page)).toBeVisible();
    await expect(page.getByText('This check does not send a notification or mark a report as read.',{exact:true})).toBeVisible();
    expect(await calls(request)).toEqual([]);
    await check(page).click();
    const reports=page.getByRole('region',{name:'Released reports Linked child: Synthetic Learner',exact:true});
    await expect(reports.getByText('Synthetic Learner',{exact:true})).toBeVisible();
    await expect(reports.getByRole('status'))
      .toHaveText('Report availability was found for this selection. Open Released reports to check access to the report.');
    expect(await calls(request)).toEqual([{scope:'child',method:'GET'}]);
    await expect(page.getByText('Released version 91',{exact:false})).toHaveCount(0);
    expect(page.url()).not.toContain('fd070001');
    await page.getByRole('link',{name:'Open report card for Report Term 01, Fixture Progress Summary, version 2'}).click();
    await expect(page.getByRole('article',{name:'Released report card'})).toBeVisible();
    await expect(check(page)).toHaveCount(0);
    expect(await calls(request)).toHaveLength(1);
  }finally{await patch(request,'none',true);}
});

test('own action is isolated from selected child, and denied or invalid responses never masquerade as empty',async({page,request})=>{
  await patch(request,'none',true);await signIn(page,'student');
  try{
    expect((await page.goto(selected))?.status()).toBe(404);
    await page.goto(base+'?mode=student');
    await expect(check(page)).toBeVisible();
    await expect(page.getByText('This check does not send a notification or mark a report as read.',{exact:true})).toBeVisible();
    expect(await calls(request)).toEqual([]);
    await check(page).click();
    await expect(page.getByText('No availability was found for this selection.',{exact:false})).toBeVisible();
    expect(await calls(request)).toEqual([{scope:'self',method:'GET'}]);
    await page.reload();
    await expect(page.getByText('No availability was found for this selection.',{exact:false})).toHaveCount(0);
    expect(await calls(request)).toHaveLength(1);
    for(const mode of ['revoked','malformed','duplicate','missing-cache','oversize','offline']){
      await patch(request,mode,true);
      await page.reload();
      await check(page).click();
      await expect(page.getByText('Report availability could not be checked.',{exact:false})).toBeVisible();
      await expect(page.getByText('MUST NOT SHOW PRIVATE FIXTURE MARKER')).toHaveCount(0);
      expect(await calls(request)).toEqual([{scope:'self',method:'GET'}]);
    }
    await expect(page.getByRole('link',{name:'Open report card for Report Term 01, Fixture Progress Summary, version 2'})).toBeVisible();
  }finally{await patch(request,'none',true);}
});

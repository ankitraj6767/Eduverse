import {test,expect as standardExpect,type Page,type APIRequestContext} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
const school='0ebc2000-0000-4000-8000-000000000001',id='0ebc2000-0000-4000-8000-000000000002';
const route='/workspace/'+school+'/campuses',api='/api/v1/schools/'+school+'/campuses',observation=api+'/creation/observation';
const health='http://127.0.0.1:8024/health/campus-creation-observation';
const proposal={code:'EXACT_CAMPUS',label:'Synthetic Observation Campus'};
type Call={method:string;path:string;query:string;body?:unknown};
const set=(request:APIRequestContext,mode:string,reset=false)=>request.post(health,{data:{mode,reset}});
const snapshot=async(request:APIRequestContext)=>await (await request.get(health)).json() as {events:Call[]};
const postCalls=async(request:APIRequestContext)=>(await snapshot(request)).events.filter(c=>c.method==='POST');
async function signIn(page:Page){
  await page.goto('/workspace');await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function uncertainCreate(page:Page,request:APIRequestContext){
  await page.goto(route);
  await page.getByRole('textbox',{name:'Campus code'}).fill('  exact_campus  ');
  await page.getByRole('textbox',{name:'Campus label'}).fill(proposal.label);
  await page.getByRole('button',{name:'Review new campus'}).click();
  const form=page.getByRole('form',{name:'Create reviewed campus'});
  await expect(form.getByRole('button',{name:'Create reviewed campus'})).toBeDisabled();
  expect(await postCalls(request)).toEqual([]);
  await form.getByRole('checkbox').check();
  await form.getByRole('button',{name:'Create reviewed campus'}).click();
  await expect(form.getByRole('alert')).toContainText('The result could not be confirmed.');
  await expect(form.getByRole('button',{name:'Create reviewed campus'})).toBeDisabled();
  await expect(page.getByRole('link',{name:'Open created campus'})).toHaveCount(0);
  expect(await postCalls(request)).toEqual([{method:'POST',path:api,query:'',body:proposal}]);
  const check=page.getByRole('form',{name:'Read-only check of uncertain campus creation'});
  await expect(check.getByRole('button',{name:'Check exact initial campus without creating'})).toBeVisible();
  return {form,check};
}
test('ambiguous campus create is observed explicitly by exact code and label without a second create or causal receipt',async({page,request})=>{
  test.setTimeout(240_000);
  await set(request,'enabled',true);
  try{
    await signIn(page);
    const {form,check}=await uncertainCreate(page,request);
    await check.getByRole('button',{name:'Check exact initial campus without creating'}).click();
    await expect(form.getByRole('status')).toContainText('An exact matching initial campus entry is currently recorded.');
    await expect(form.getByRole('status')).toContainText('This does not establish which request created it.');
    await expect(form).toContainText('Observed campus reference:');
    await expect(form).toContainText(id);
    await expect(form.getByRole('link',{name:'Open created campus'})).toHaveCount(0);
    await expect(form.getByRole('button',{name:'Create reviewed campus'})).toBeDisabled();
    await expect(page.getByRole('form',{name:'Read-only check of uncertain campus creation'})).toHaveCount(0);
    const link=form.getByRole('link',{name:'Open observed campus'});
    await expect(link).toHaveAttribute('href',route+'/'+id);
    expect(await postCalls(request)).toEqual([{method:'POST',path:api,query:'',body:proposal},{method:'POST',path:observation,query:'',body:proposal}]);
    expect(page.url()).not.toContain(proposal.code);
    await link.click();
    await expect(page.getByRole('heading',{name:proposal.label})).toBeVisible();
    expect((await postCalls(request)).filter(c=>c.path===api)).toHaveLength(1);
  }finally{await set(request,'absent',true);}
});

test('malformed, missing and denied campus observations stay neutral and cannot resend or expose a receipt',async({page,request})=>{
  test.setTimeout(240_000);
  await set(request,'enabled',true);
  try{
    await signIn(page);
    for(const mode of ['malformed','no-match','deny','late-deny']){
      await set(request,'enabled',true);
      const {form,check}=await uncertainCreate(page,request);
      await set(request,mode);
      await check.getByRole('button',{name:'Check exact initial campus without creating'}).click();
      await expect(form.getByRole('alert')).toContainText('The exact initial campus could not be confirmed.');
      await expect(form.getByRole('alert')).toContainText('This does not establish whether the earlier request created anything.');
      await expect(form.getByRole('button',{name:'Create reviewed campus'})).toBeDisabled();
      await expect(form.getByRole('link',{name:/Open (created|observed) campus/})).toHaveCount(0);
      await expect(form.getByText(id,{exact:false})).toHaveCount(0);
      await expect(form.getByText('PRIVATE UNEXPECTED OBSERVATION')).toHaveCount(0);
      await expect(page.getByRole('form',{name:'Read-only check of uncertain campus creation'})).toHaveCount(0);
      expect(await postCalls(request)).toEqual([{method:'POST',path:api,query:'',body:proposal},
        ...(mode==='deny'?[]:[{method:'POST',path:observation,query:'',body:proposal}])]);
    }
  }finally{await set(request,'absent',true);}
});

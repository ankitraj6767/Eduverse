import {expect,test} from '@playwright/test';

const school='/workspace/b14c6f25-732a-4aa0-90a1-cdf19dd047f9';
const readOnly='/workspace/b14c6f25-732a-4aa0-90a1-cdf19dd047fa';
const nonmember='/workspace/da2dac93-a7d3-4498-a5ed-0082d4b42eb8';
const suffix='/student-record-sample.csv';
const control='http://127.0.0.1:8024/health/student-record-sample';
const filename='eduverse-student-record-sample-v1.csv';
const bytes=Buffer.from('studentNumber,displayName\r\nEXAMPLE-001,Sample learner (fictional)\r\n','utf8');

test('student CSV sample downloads fictional bytes and refuses an already displayed link after grant removal',async({page,request})=>{
  test.setTimeout(120_000);
  const setGrant=async(canCreate:boolean)=>{
    const result=await request.post(control,{data:{canCreate}});
    expect(result.status()).toBe(200);
    expect(await result.json()).toEqual({canCreate});
  };
  await setGrant(true);
  const seen:string[]=[];
  page.on('request',item=>{
    const url=new URL(item.url());
    if(url.pathname.endsWith(suffix))seen.push(item.method()+' '+url.pathname+url.search);
  });
  const downloads:string[]=[];
  page.on('download',file=>downloads.push(file.suggestedFilename()));
  const link=page.getByRole('link',{name:'Download sample student CSV',exact:true});
  try{
    const signedOut=await page.request.get(school+suffix,{headers:{'sec-fetch-site':'same-origin'}});
    expect(signedOut.status()).toBe(401);
    expect(signedOut.headers()['content-disposition']).toBeUndefined();
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();

    await page.goto(readOnly);
    await expect(page.getByRole('heading',{name:'Student directory',exact:true})).toBeVisible();
    await expect(page.getByRole('navigation',{name:'Breadcrumb'}).getByText('Fictional Read-only CSV School',{exact:true})).toBeVisible();
    await expect(page.getByText('Add student',{exact:true})).toHaveCount(0);
    await expect(link).toHaveCount(0);
    for(const scope of [readOnly,nonmember]){
      const denied=await page.request.get(scope+suffix,{headers:{'sec-fetch-site':'same-origin'}});
      expect(denied.status(),scope).toBe(404);
      expect(denied.headers()['cache-control']).toBe('private, no-store');
      expect(denied.headers()['content-disposition']).toBeUndefined();
    }

    await page.goto(school);
    await expect(page.getByRole('heading',{name:'School workspace',exact:true})).toBeVisible();
    await expect(page.getByRole('navigation',{name:'Breadcrumb'}).getByText('Fictional Student CSV School',{exact:true})).toBeVisible();
    await page.getByText('Add student',{exact:true}).click();
    await expect(link).toHaveAttribute('href',school+suffix);
    await expect(page.getByText('The file contains a fictional example for these two fields.',{exact:false})).toBeVisible();
    await link.hover();
    expect(seen).toEqual([]);
    const downloading=page.waitForEvent('download');
    await link.click();
    const file=await downloading;
    expect(new URL(file.url()).origin).toBe(new URL(page.url()).origin);
    expect(new URL(file.url()).pathname).toBe(school+suffix);
    expect(file.suggestedFilename()).toBe(filename);
    const chunks:Buffer[]=[];
    for await(const chunk of await file.createReadStream())chunks.push(Buffer.from(chunk));
    expect(Buffer.concat(chunks)).toEqual(bytes);
    expect(seen).toEqual(['GET '+school+suffix]);

    // Keep the already rendered link and same session. Recheck authority on that actual click, not a reload.
    await setGrant(false);
    await expect(link).toBeVisible();
    const refusal=page.waitForResponse(reply=>new URL(reply.url()).pathname===school+suffix);
    await link.click();
    const denied=await refusal;
    expect(denied.status()).toBe(404);
    expect(denied.headers()['cache-control']).toBe('private, no-store');
    expect(denied.headers()['content-disposition']).toBeUndefined();
    expect(await denied.json()).toEqual({message:'This sample CSV is unavailable.'});
    expect(downloads).toEqual([filename]);
    expect(seen).toEqual(['GET '+school+suffix,'GET '+school+suffix]);
    await page.goto(school);
    await expect(page.getByText('Add student',{exact:true})).toHaveCount(0);
    await expect(link).toHaveCount(0);
  }finally{
    await setGrant(true);
  }
});

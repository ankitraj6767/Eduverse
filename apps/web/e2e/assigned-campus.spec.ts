import {expect,test} from '@playwright/test';

const id=(n:number)=>'c07f6910-0c06-44e1-a973-'+String(n).padStart(12,'0');
const school=id(105), broadReader=id(101), campus=id(71), unassigned=id(72);
const workspace=(schoolId:string)=>'/workspace/'+schoolId;
const entry=(schoolId:string)=>workspace(schoolId)+'/my-campus-access';
const known=(schoolId:string,campusId:string)=>entry(schoolId)+'?'+new URLSearchParams({campus:campusId});
const trace='http://127.0.0.1:8024/health/assigned-campus';
const scopedCall=(campusId:string)=>({method:'GET',path:'/api/v1/schools/'+school+'/my-campus-access/'+campusId,query:''});

test('signed assigned-only staff check one known campus and lose exact access after the assignment changes',async({page,request})=>{
  const command=async(mode:string)=>expect((await request.post(trace+'/'+mode)).ok()).toBe(true);
  const calls=async()=>{
    const response=await request.get(trace);
    expect(response.ok()).toBe(true);
    return await response.json() as {method:string;path:string;query:string}[];
  };
  await command('reset');
  try{
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
    await page.getByRole('link',{name:/Fictional Assigned Campus School/}).click();
    const entryLink=page.getByRole('link',{name:'Check a known assigned campus',exact:true});
    await expect(entryLink).toHaveAttribute('href',entry(school));
    await expect(page.getByRole('link',{name:'Campus directory',exact:true})).toHaveCount(0);
    await entryLink.click();
    await expect(page.getByRole('heading',{name:'Check assigned campus',exact:true})).toBeVisible();
    await expect(page.getByRole('region',{name:'Recorded assigned campus'})).toHaveCount(0);
    expect(await calls()).toEqual([]);

    const form=page.getByRole('form',{name:'Check a known assigned campus'});
    await form.getByLabel('Campus reference').fill(campus.toUpperCase());
    const navigation=page.waitForResponse(response=>
      response.request().isNavigationRequest()&&new URL(response.url()).pathname===entry(school));
    await form.getByRole('button',{name:'Check campus',exact:true}).click();
    expect((await navigation).headers()['cache-control']).toContain('no-store');
    const result=page.getByRole('region',{name:'Recorded assigned campus'});
    await expect(result.getByText('Fictional Assigned Site',{exact:true})).toBeVisible();
    await expect(result.getByText('ASSIGNED_SITE',{exact:true})).toBeVisible();
    expect(await calls()).toEqual([scopedCall(campus)]);

    await page.goto(known(school,unassigned));
    await expect(page.getByRole('alert')).toContainText('This campus is not available to your account in this school.');
    await expect(result).toHaveCount(0);
    expect((await page.goto(known(broadReader,campus)))?.status()).toBe(404);
    await expect(page.getByText('Fictional Assigned Site',{exact:true})).toHaveCount(0);
    await page.goto(workspace(broadReader));
    await expect(entryLink).toHaveCount(0);
    expect(await calls()).toEqual([scopedCall(campus),scopedCall(unassigned)]);

    await page.goto(known(school,campus));
    await expect(result).toBeVisible();
    await command('revoke');
    await page.reload();
    await expect(page.getByRole('alert')).toContainText('This campus is not available to your account in this school.');
    await expect(result).toHaveCount(0);
    expect(await calls()).toEqual([scopedCall(campus),scopedCall(unassigned),scopedCall(campus),scopedCall(campus)]);

    await command('directory-off');
    await page.goto(workspace(school));
    await expect(entryLink).toBeVisible(); // The narrow role is still in the current membership.
    await page.goto(known(school,campus));
    await expect(page.getByRole('alert')).toContainText('This campus is not available to your account in this school.');
    await expect(result).toHaveCount(0);
    expect(await calls()).toHaveLength(5);
    expect((await calls()).at(-1)).toEqual(scopedCall(campus));

    await command('role-off');
    await page.goto(workspace(school));
    await expect(entryLink).toHaveCount(0);
    expect((await page.goto(known(school,campus)))?.status()).toBe(404);
    expect(await calls()).toHaveLength(5);
  }finally{await command('reset');}
});

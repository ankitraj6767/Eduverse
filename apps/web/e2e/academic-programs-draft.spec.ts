import {expect,test} from '@playwright/test';

const webOrigin='http://127.0.0.1:3024';
const school='/workspace/044cc0f1-3614-486a-9085-a8dd7f303001';
const savedPath=school+'/academic-programs-draft';
const privateTitle='Fictional Academic Programs';

test('disposable Programs author reviews and saves one private draft, then reads the exact saved revision',async({browser,context,page,baseURL})=>{
  expect(baseURL).toBe(webOrigin);
  await context.addCookies([{name:'fixture-programs-editor',value:'enabled',url:webOrigin,httpOnly:true,sameSite:'Lax'}]);
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await page.getByRole('link',{name:/Fictional Programs Editor School/}).click();
  await expect(page).toHaveURL(webOrigin+school);
  await page.getByRole('link',{name:'View private Academic Programs draft',exact:true}).click();
  await expect(page).toHaveURL(webOrigin+savedPath);
  await expect(page.getByText('There is no saved Academic Programs draft.',{exact:true})).toBeVisible();
  await page.getByRole('link',{name:'Edit private draft',exact:true}).click();

  await page.getByLabel('Draft title',{exact:true}).fill(privateTitle);
  await page.getByLabel('Programs heading',{exact:true}).fill('Programmes');
  await page.getByLabel('Program 1 name',{exact:true}).fill('Fictional applied arts');
  await page.getByLabel('Program 1 summary',{exact:true}).fill('A fictional studio course.');
  await page.getByRole('button',{name:'Add Overview',exact:true}).click();
  await page.getByLabel('Overview heading',{exact:true}).fill('Overview of learning');
  await page.getByLabel('Overview text',{exact:true}).fill('Project-based study in this fictional school.');
  await page.getByRole('button',{name:'Move Overview up',exact:true}).click();
  await page.getByRole('button',{name:'Review private draft',exact:true}).click();
  const editor=page.getByRole('region',{name:'Private draft editor'});
  const sections=editor.locator('ol').first().locator(':scope > li');
  await expect(sections).toHaveCount(2);
  await expect(sections.nth(0).locator('strong')).toHaveText('Overview: Overview of learning');
  await expect(sections.nth(0).getByText('Project-based study in this fictional school.',{exact:true})).toBeVisible();
  await expect(sections.nth(1).locator('strong')).toHaveText('Programs: Programmes');
  await expect(sections.nth(1).getByText('Fictional applied arts: A fictional studio course.',{exact:true})).toBeVisible();
  const confirmation=editor.getByRole('form',{name:'Confirm private draft save'});
  await confirmation.getByRole('checkbox',{name:'Save this order and text as a new private revision'}).check();
  await confirmation.getByRole('button',{name:'Save private draft',exact:true}).click();
  await expect(editor.getByRole('status')).toHaveText('Private draft revision 1 saved. Nothing was published.');
  await expect(confirmation).toHaveCount(0);

  const [saved]=await Promise.all([context.waitForEvent('page'),
    editor.getByRole('link',{name:'Open saved draft in a new tab',exact:true}).click()]);
  await expect(saved).toHaveURL(webOrigin+savedPath);
  const record=saved.getByRole('region',{name:privateTitle,exact:true});
  await expect(record.getByText('Saved draft revision 1',{exact:true})).toBeVisible();
  await expect(record.getByRole('heading',{level:3})).toHaveText(['Overview of learning','Programmes']);
  await expect(record.getByText('Fictional applied arts',{exact:true})).toBeVisible();
  await expect(record.getByText('A fictional studio course.',{exact:true})).toBeVisible();

  const baseline=await browser.newContext();
  try{
    const regular=await baseline.newPage();
    await regular.goto(webOrigin+'/workspace');
    await regular.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(regular).toHaveURL(webOrigin+'/workspace');
    await expect(regular.getByRole('link',{name:/Fictional Programs Editor School/})).toHaveCount(0);
    expect((await regular.goto(webOrigin+savedPath+'/edit'))?.status()).toBe(404);
    await expect(regular.getByText(privateTitle,{exact:true})).toHaveCount(0);
    expect((await regular.goto(webOrigin+'/schools/fictional-programs-editor/academic-programs'))?.status()).toBe(404);
  }finally{await baseline.close();}
});

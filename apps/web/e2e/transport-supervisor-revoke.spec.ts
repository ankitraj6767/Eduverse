import {expect,test,type Page} from '@playwright/test';

const school='/workspace/2714133b-fc5a-4ac3-8e29-223f3c6b52a2';
const route=school+'/transport-routes/b48222cb-51d7-4c0e-8493-3e4212a7f692';
const assigned='/workspace/5a7d6274-3f9c-4745-98b4-1dd80653a4ea/transport-routes/a6c71d66-d01b-4c02-b331-50dfb028786d';
const stats='http://127.0.0.1:8024/health/transport-supervisor-revoke';
const exactSubject='synthetic-reviewed-supervisor';
const otherSubject='synthetic-other-supervisor';
const confirmation='Confirm exact supervisor grant revocation';
const selectedGrantID='74642f83-839e-4d46-8d20-7d3430fbd321';
const staleMessage='This grant or your access changed. Reload the current grants before continuing.';
const confirm=(page:Page)=>page.getByRole('form',{name:confirmation});

test.describe.configure({timeout:120_000});

test('an exact reviewed supervisor grant revokes once; old pages and lost authority cannot revoke',async({page,context,request})=>{
  try{
    expect((await request.put(stats)).ok()).toBeTruthy();
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
    await page.goto(assigned+'?assignedOnly=true');
    await expect(page.getByRole('heading',{name:'Published assigned route'})).toBeVisible();
    await expect(page.getByRole('link',{name:'View route supervisor grants'})).toHaveCount(0);
    expect((await page.goto(assigned+'/supervisors'))?.status()).toBe(404);

    await page.goto(route);
    await page.getByRole('link',{name:'View route supervisor grants'}).click();
    await expect(page.getByRole('heading',{name:'Active grants for this route'})).toBeVisible();
    await expect(confirm(page)).toHaveCount(0);
    await expect(page.getByRole('link',{name:'Review revocation for account '+otherSubject})).toBeVisible();
    const selected=page.getByRole('link',{name:'Review revocation for account '+exactSubject});
    const href=await selected.getAttribute('href');
    expect(href).toMatch(/\?review=[A-Za-z0-9_.-]+$/);
    expect(href).not.toContain(selectedGrantID);
    await selected.click();
    const review=page.getByRole('region',{name:'Review route grant revocation'});
    await expect(review).toContainText(exactSubject);
    await expect(review).not.toContainText(otherSubject);
    await expect(page.getByText(selectedGrantID,{exact:false})).toHaveCount(0);

    const old=await context.newPage();
    try{
      const response=await old.goto(page.url());
      expect(response?.headers()['cache-control']).toContain('no-store');
      await expect(confirm(old)).toBeVisible();
      await expect(confirm(old).getByRole('checkbox')).not.toBeChecked();
      await confirm(page).getByRole('checkbox').check();
      await confirm(page).getByRole('button',{name:'Revoke route grant'}).click();
      await expect(confirm(page).getByRole('status')).toHaveText('This route supervisor grant is no longer active.');
      await expect(confirm(page).getByRole('button',{name:'Revoke route grant'})).toHaveCount(0);

      await confirm(old).getByRole('checkbox').check();
      await confirm(old).getByRole('button',{name:'Revoke route grant'}).click();
      await expect(confirm(old).getByRole('status')).toHaveText(staleMessage);
      await expect(confirm(old).getByRole('button',{name:'Revoke route grant'})).toHaveCount(0);
    }finally{await old.close();}

    await page.getByRole('link',{name:'Return to current grants'}).click();
    await expect(page.getByRole('link',{name:'Review revocation for account '+exactSubject})).toHaveCount(0);
    await page.getByRole('link',{name:'Review revocation for account '+otherSubject}).click();
    await expect(confirm(page)).toBeVisible();
    expect((await request.patch(stats)).ok()).toBeTruthy();
    await confirm(page).getByRole('checkbox').check();
    await confirm(page).getByRole('button',{name:'Revoke route grant'}).click();
    await expect(confirm(page).getByRole('status')).toHaveText(staleMessage);
    const state=await request.get(stats);
    expect(state.ok()).toBeTruthy();
    expect(await state.json()).toEqual({
      putAttempts:1,otherMethods:0,selectedActive:false,otherActive:true,
    });
    expect((await page.goto(route+'/supervisors'))?.status()).toBe(404);
  }finally{expect((await request.delete(stats)).ok()).toBeTruthy();}
});

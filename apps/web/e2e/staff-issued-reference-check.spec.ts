import { expect as standardExpect, test } from '@playwright/test';

const expect = standardExpect.configure({ timeout: 20_000 });
test.describe.configure({ timeout: 130_000 });
const school='984fa876-e2b7-4de5-8eef-1d7bda639e0f', other='1431b55c-c8db-4940-9f82-4cc68dfaa5cb';
const invoice='5f34e6c4-ce4e-4e0f-9622-2151dd2e9baf', student='5b79bb03-9c29-4742-a7ab-ec11dee3e38e';
const root='/workspace/'+school+'/fees/invoices', trace='http://127.0.0.1:8024/health/fee-issued-reference';
const reference='FEE-'+'A'.repeat(32), partial='FEE-'+'B'.repeat(32), missing='FEE-'+'C'.repeat(32);
const lookup={action:'lookup',method:'POST',matched:true}, detail={action:'detail',method:'GET',matched:true};

test('staff verifies one exact issued reference and rechecks it without opening any payment workflow',async ({page,request})=>{
  const setMode=async(mode:'current'|'stale'|'revoked',reset=false)=>{
    expect((await request.post(trace,{data:{mode,reset}})).ok()).toBe(true);
  };
  const calls=async():Promise<unknown[]> => (await request.get(trace)).json();
  await setMode('current',true);
  try{
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
    await page.goto(root);
    const panel=page.getByRole('region',{name:'Check an issued invoice reference'});
    const input=panel.getByLabel('Issued invoice reference');
    const check=panel.getByRole('button',{name:'Check exact reference'});
    const next=panel.getByRole('link',{name:'Open the verified issuance check'});
    const alert=panel.getByRole('alert');
    await expect(input).toBeVisible();
    expect(await calls()).toEqual([]);
    await input.fill(' '+reference.toLowerCase()+' ');
    await check.click();
    await expect(next).toBeVisible();
    expect(await calls()).toEqual([lookup,detail]);
    const href=await next.getAttribute('href');
    expect(href).toMatch(new RegExp('^'+root+'/reference-check/'));
    expect(href).not.toContain(reference);
    expect(href).not.toContain(invoice);
    await next.click();

    const verified=page.getByRole('region',{name:'Issued invoice check'});
    await expect(verified.getByRole('status')).toHaveText('The school has recorded this exact invoice as issued.');
    await expect(verified.getByRole('link',{name:'Open the authorized invoice record'})).toHaveAttribute('href',root+'/'+invoice);
    await expect(verified).not.toContainText(reference);
    await expect(verified).not.toContainText(student);
    await expect(verified).not.toContainText('Private synthetic line');
    await expect(verified.getByRole('link',{name:/payment|ledger|export|receipt/i})).toHaveCount(0);
    expect(await calls()).toEqual([lookup,detail,detail]);

    expect((await page.goto(href!.replace(school,other)))?.status()).toBe(404);
    await expect(page.getByText('The school has recorded this exact invoice as issued.')).toHaveCount(0);
    expect(await calls()).toEqual([lookup,detail,detail]);

    await setMode('stale');
    await page.goto(href!);
    await expect(verified.getByRole('alert')).toHaveText('Could not verify this exact issued invoice. No invoice was shown.');
    await expect(verified.getByRole('link',{name:'Open the authorized invoice record'})).toHaveCount(0);
    expect(await calls()).toEqual([lookup,detail,detail,detail]);

    await setMode('revoked');
    await page.goto(href!);
    await expect(verified.getByRole('alert')).toBeVisible();
    await expect(verified.getByRole('link',{name:'Open the authorized invoice record'})).toHaveCount(0);
    expect(await calls()).toEqual([lookup,detail,detail,detail,detail]);

    await setMode('current');
    await page.goto(root);
    await input.fill(missing);
    await check.click();
    await expect(alert).toHaveText('Could not verify this exact issued invoice. No invoice was shown.');
    await expect(next).toHaveCount(0);
    expect((await calls()).slice(5)).toEqual([{...lookup,matched:false}]);

    await input.fill('invalid://reference');
    await expect(alert).toHaveCount(0);
    await check.click();
    await expect(alert).toBeVisible();
    await expect(next).toHaveCount(0);
    expect((await calls()).slice(5)).toEqual([{...lookup,matched:false}]);

    await input.fill(partial);
    await expect(alert).toHaveCount(0);
    await check.click();
    await expect(alert).toBeVisible();
    await expect(next).toHaveCount(0);
    expect((await calls()).slice(5)).toEqual([{...lookup,matched:false},lookup]);
    expect(page.url()).not.toMatch(/invalid|FEE-|reference-check/);
  }finally{await setMode('current',true);}
});

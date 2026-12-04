import { expect, test } from '@playwright/test';

const school='0dc243d2-27a9-465a-92c9-1e93b127c3c8';
const ticket='11be65a6-5ab6-47e4-8896-a692cdaab12a';
const queue='/workspace/'+school+'/helpdesk/queue/'+ticket;
const controls='http://127.0.0.1:8024/health/staff-helpdesk-claim-check';
const privateBody='Synthetic private claim verification text.';
type Trace = {
  armed:boolean; calls:{method:string;operation:string|null}[];
  recorded:{state:string;revision:number;assignedToMe:boolean}|null;
};

test('staff verifies the exact committed uncertain claim without a second write',async({page,request,baseURL})=>{
  const armed=await request.put(controls);
  expect(armed.ok()).toBe(true);
  try {
    expect(await armed.json()).toEqual({armed:true,calls:[],recorded:{state:'OPEN',revision:0,assignedToMe:false}});
    const trace=async():Promise<Trace>=>{
      const res=await request.get(controls);
      expect(res.ok()).toBe(true);
      return res.json();
    };
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();

    expect((await page.goto(queue))?.status()).toBe(200);
    const reviewed=page.getByRole('form',{name:'Claim reviewed ticket'});
    await expect(reviewed.getByText('Reviewed revision: 0.',{exact:true})).toBeVisible();
    await expect(page.getByText(privateBody,{exact:true})).toBeVisible();
    await reviewed.getByRole('checkbox').check();
    const submit=reviewed.getByRole('button',{name:'Claim reviewed ticket'});
    await expect(submit).toBeEnabled();
    await submit.click();

    await expect(reviewed.getByRole('alert')).toContainText('The change was not confirmed.');
    await expect(submit).toBeDisabled();
    await expect(reviewed.getByText(/^Receipt:/)).toHaveCount(0);
    const check=reviewed.getByRole('link',{name:'Check the current assignment for this claim',exact:true});
    await expect(check).toBeVisible();
    const target=await check.getAttribute('href');
    const url=target&&baseURL?new URL(target,baseURL):null;
    expect(!!url&&url.origin===baseURL&&url.pathname===queue+'/claim-check'&&
      [...url.searchParams.keys()].join(',')==='review'&&!!url.searchParams.get('review')).toBe(true);

    const first=await trace();
    expect(first.armed).toBe(false);
    expect(first.recorded).toEqual({state:'IN_PROGRESS',revision:1,assignedToMe:true});
    expect(first.calls.filter(call=>call.method==='PUT')).toEqual([{method:'PUT',operation:'claim'}]);
    expect(first.calls.slice(-2)).toEqual([{method:'GET',operation:null},{method:'PUT',operation:'claim'}]);

    await check.click();
    await expect(page.getByRole('heading',{name:'Check reviewed helpdesk claim',exact:true})).toBeVisible();
    expect(new URL(page.url()).pathname===queue+'/claim-check').toBe(true);
    await expect(page.getByRole('status')).toContainText('now in progress and assigned to your account at the next revision (1)');
    await expect(page.getByText('This checks the current record only.',{exact:false})).toBeVisible();
    await expect(page.getByText(privateBody,{exact:true})).toHaveCount(0);
    await expect(page.getByRole('form',{name:'Claim reviewed ticket'})).toHaveCount(0);

    const current=await trace();
    expect(current.recorded).toEqual(first.recorded);
    expect(current.calls).toEqual([...first.calls,{method:'GET',operation:null}]);
  } finally {
    const reset=await request.delete(controls);
    expect(reset.ok()).toBe(true);
    expect(await reset.json()).toEqual({armed:false,calls:[],recorded:null});
  }
});

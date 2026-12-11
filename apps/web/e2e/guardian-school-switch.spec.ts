import {randomUUID} from 'node:crypto';
import {CHILD_PAGE_SIZE} from '../lib/guardian-contracts.ts';
import {expect,test,type Page} from '@playwright/test';

const chooser='/workspace';
const outsider='2fb157e0-5fcb-4000-8000-000000000003';
const health='http://127.0.0.1:8024/health/guardian-school-switch';
const schools=[
  {id:'2fb157e0-5fcb-4000-8000-000000000001',name:'Fictional Alder Guardian School',child:'Fictional Alder Linked Learner',notices:true},
  {id:'2fb157e0-5fcb-4000-8000-000000000002',name:'Fictional Birch Guardian School',child:'Fictional Birch Linked Learner',notices:false},
];
const schoolPath=(id:string)=>chooser+'/'+id;
const schoolChoice=(page:Page,name:string)=>page.getByRole('link',{name:new RegExp(name)});

test('one guardian session switches between two schools without carrying child or module state',async({page,context,request})=>{
  const initial=await request.get(health);
  expect(initial.ok()).toBeTruthy();
  const baseline=await initial.json();
  expect(baseline.fixture).toBe('guardian-school-switch');
  expect(baseline.unknownChildren).toBe(0);
  await context.addCookies([{name:'fixture-guardian-switch',value:'enabled',domain:'127.0.0.1',path:'/authorize'}]);
  await page.goto(chooser);
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();

  for(const [current,other] of [[schools[0],schools[1]],[schools[1],schools[0]],[schools[0],schools[1]]]) {
    await expect(schoolChoice(page,current.name)).toBeVisible();
    await expect(schoolChoice(page,other.name)).toBeVisible();
    await expect(page.getByText(other.child,{exact:true})).toHaveCount(0);
    await schoolChoice(page,current.name).click();
    await expect(page).toHaveURL(new RegExp(schoolPath(current.id)+'$'));
    const main=page.getByRole('main');
    const tools=main.getByRole('navigation',{name:'Workspace tools'});
    await expect(main.getByRole('heading',{name:'School workspace',exact:true})).toBeVisible();
    await expect(main.getByRole('heading',{name:'Student directory'})).toHaveCount(0);
    await expect(main.getByText(current.name,{exact:true}).first()).toBeVisible();
    await expect(main.getByText(other.name,{exact:true})).toHaveCount(0);
    const notice=tools.getByRole('link',{name:'School announcements',exact:true});
    if(current.notices) await expect(notice).toBeVisible(); else await expect(notice).toHaveCount(0);
    await tools.getByRole('link',{name:'My children',exact:true}).click();
    await expect(page).toHaveURL(new RegExp(schoolPath(current.id)+'/my-children$'));
    const pupils=main.getByRole('region',{name:'Linked students'});
    await expect(pupils.getByText(current.child,{exact:true})).toBeVisible();
    await expect(pupils.getByText(other.child,{exact:true})).toHaveCount(0);
    await expect(main.getByText(other.name,{exact:true})).toHaveCount(0);
    await main.getByRole('link',{name:'School workspaces',exact:true}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
  }
  // Full-document entries qualify native history regardless of Next Link router history.
  // This does not assume whether Chromium restores from BFCache or fetches again.
  const childPath=(school:typeof schools[number])=>schoolPath(school.id)+'/my-children';
  const expectChildHistoryScope=async(current:typeof schools[number],previous:typeof schools[number])=>{
    await expect(page).toHaveURL(new RegExp(childPath(current)+'$'));
    const main=page.getByRole('main');
    await expect(main.getByRole('heading',{name:'My children',exact:true})).toBeVisible();
    const students=main.getByRole('region',{name:'Linked students'});
    await expect(students.getByText(current.child,{exact:true})).toBeVisible();
    await expect(main.getByText(previous.child,{exact:true})).toHaveCount(0);
    await expect(main.getByRole('link',{name:current.name,exact:true})).toBeVisible();
    await expect(main.getByText(previous.name,{exact:true})).toHaveCount(0);
  };
  await page.goto(childPath(schools[0]));
  await expectChildHistoryScope(schools[0],schools[1]);
  await page.goto(childPath(schools[1]));
  await expectChildHistoryScope(schools[1],schools[0]);
  await page.goBack();
  await expectChildHistoryScope(schools[0],schools[1]);
  await page.goForward();
  await expectChildHistoryScope(schools[1],schools[0]);

  const denied=await page.goto(schoolPath(outsider)+'/my-children');
  expect(denied?.status()).toBe(404);
  for(const school of schools) await expect(page.getByText(school.child,{exact:true})).toHaveCount(0);
  const after=await request.get(health);
  expect(after.ok()).toBeTruthy();
  const observed=await after.json();
  for(const i of [0,1]) {
    expect(observed.scopedChildren[i]).toBeGreaterThan(baseline.scopedChildren[i]);
    expect(observed.announcementChecks[i]).toBeGreaterThan(baseline.announcementChecks[i]);
  }
  expect(observed.unknownChildren).toBe(0);
});

test('current child reproof retains a sibling and restores actions only on exact manual reload',async({page,context,request})=>{
  const anchor='1fb157e0-5fcb-4000-8000-'+randomUUID().slice(-12);
  const exactPage=schoolPath(schools[0].id)+'/my-children?after='+anchor;
  const removed='Fictional Former Alder Learner';
  const sibling='Fictional Retained Alder Sibling';
  const readTrace=async()=>{
    const response=await request.get(health);
    expect(response.ok()).toBeTruthy();
    const payload=await response.json();
    return payload.refreshCases[anchor];
  };
  await context.addCookies([{name:'fixture-guardian-switch',value:'enabled',domain:'127.0.0.1',path:'/authorize'}]);
  await page.goto(chooser);
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
  await expect(schoolChoice(page,schools[0].name)).toBeVisible();
  await expect(schoolChoice(page,schools[1].name)).toBeVisible();

  const secondProof=await page.goto(exactPage);
  expect(secondProof?.status()).toBe(200);
  expect(secondProof?.headers()['cache-control']).toContain('no-store');
  expect(await secondProof?.text()).not.toContain(removed);
  const pupils=page.getByRole('region',{name:'Linked students',exact:true});
  const reload=pupils.getByRole('link',{name:'Reload available actions',exact:true});
  const currentAction=pupils.getByRole('link',{name:'View positive recognition for '+sibling,exact:true});
  const limit=String(CHILD_PAGE_SIZE+1);
  await expect(pupils.getByText(sibling,{exact:true})).toBeVisible();
  await expect(pupils.getByText(removed,{exact:true})).toHaveCount(0);
  await expect(pupils.getByRole('link',{name:/View positive recognition/})).toHaveCount(0);
  await expect(pupils.locator('a[href*="selection="]')).toHaveCount(0);
  await expect(reload).toHaveAttribute('href',exactPage);
  expect(await readTrace()).toEqual({limits:[limit,limit],recognitionChecks:1});

  const refreshed=page.waitForResponse((reply)=>reply.request().isNavigationRequest()&&new URL(reply.url()).pathname+new URL(reply.url()).search===exactPage);
  await reload.click();
  const response=await refreshed;
  expect(response.status()).toBe(200);
  expect(response.request().method()).toBe('GET');
  await expect(page).toHaveURL((url)=>url.pathname+url.search===exactPage);
  await expect(pupils.getByText(sibling,{exact:true})).toBeVisible();
  await expect(pupils.getByText(removed,{exact:true})).toHaveCount(0);
  await expect(currentAction).toHaveAttribute('href',new RegExp('^'+schoolPath(schools[0].id)+'/my-recognition\\?selection='));
  await expect(pupils.getByRole('link',{name:/View positive recognition/})).toHaveCount(1);
  await expect(reload).toHaveCount(0);
  expect(await readTrace()).toEqual({limits:[limit,limit,limit,limit],recognitionChecks:2});

  await page.goto(schoolPath(schools[1].id)+'/my-children');
  await expect(pupils.getByText(schools[1].child,{exact:true})).toBeVisible();
  await expect(pupils.getByText(sibling,{exact:true})).toHaveCount(0);
  expect(await readTrace()).toEqual({limits:[limit,limit,limit,limit],recognitionChecks:2});
});

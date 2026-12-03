import {expect,test} from '@playwright/test';

// Existing signed, disposable fixture tenants; no onboarding mutations or public catalogue data.
const academic='d27906c9-0b71-48d8-8897-c58e33f44da5';
const campus='c07f6910-0c06-44e1-a973-000000000100';
const campusReader='c07f6910-0c06-44e1-a973-000000000101';
const homepage='91ec800e-8fc4-403d-a1ab-419ae7e259e8';
const year='dad77867-fa0a-4bbc-b6c9-f2077fc7f2ab';
const path=(school:string)=>'/workspace/'+school+'/setup-review';
const health='http://127.0.0.1:8024/health/';
const counters=['academic-rollover','campus-directory','homepage-cms'] as const;
type Call={school:string;method:string;op?:string;selected?:string;operation?:string;query?:string};

test('signed setup review keeps private configuration and grants separate across three schools',async({page,request})=>{
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();

  const traces=()=>Promise.all(counters.map(async key=>{
    const response=await request.get(health+key);
    expect(response.ok()).toBe(true);
    return await response.json() as Call[];
  }));
  let previous=await traces();
  async function observed(){
    const next=await traces();
    const result=next.map((rows,index)=>rows.slice(previous[index].length));
    previous=next;
    return result;
  }
  const breadcrumb=page.getByRole('navigation',{name:'Breadcrumb',exact:true});
  const academics=page.getByRole('region',{name:'Academic year',exact:true});
  const campuses=page.getByRole('region',{name:'Campuses',exact:true});
  const website=page.getByRole('region',{name:'Website and branding',exact:true});
  const modules=page.getByRole('region',{name:'Optional modules',exact:true});

  async function review(school:string,label:string){
    const response=await page.goto(path(school));
    expect(response?.status()).toBe(200);
    expect(response?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('heading',{name:'Review school setup',exact:true})).toBeVisible();
    await expect(breadcrumb.getByRole('link',{name:label,exact:true})).toHaveAttribute('href','/workspace/'+school);
    await expect(modules.getByText('This account cannot verify these settings.',{exact:true})).toBeVisible();
    await expect(modules.getByRole('link',{name:'Open module settings',exact:true})).toHaveCount(0);
  }

  await review(academic,'Fictional Rollover School 0');
  await expect(academics.getByRole('link',{name:'2090 · 2090-01-01 to 2090-12-31',exact:true}))
    .toHaveAttribute('href',path(academic)+'?year='+year);
  await expect(campuses.getByRole('link',{name:'Open campus directory',exact:true})).toHaveCount(0);
  await expect(website.getByRole('link',{name:'Open homepage content and preview',exact:true})).toHaveCount(0);
  const academicRead=await observed();
  expect(academicRead[0].map(({school,method,op})=>({school,method,op})))
    .toEqual([{school:academic,method:'GET',op:'academic-years'}]);
  expect(academicRead.slice(1)).toEqual([[],[]]);

  await review(campus,'Fictional Campus School 0');
  await expect(campuses.getByText('At least one active campus was verified.',{exact:true})).toBeVisible();
  await expect(campuses.getByRole('link',{name:'Open campus directory',exact:true})).toHaveAttribute('href','/workspace/'+campus+'/campuses');
  await expect(academics.getByRole('link',{name:'Open academic setup',exact:true})).toHaveCount(0);
  await expect(academics.getByText('2090 · 2090-01-01 to 2090-12-31',{exact:true})).toHaveCount(0);
  await expect(website.getByRole('link',{name:'Open homepage content and preview',exact:true})).toHaveCount(0);
  const campusRead=await observed();
  expect(campusRead[1].map(({school,method,selected,query})=>({school,method,selected,query})))
    .toEqual([{school:campus,method:'GET',selected:undefined,query:'?limit=31'}]);
  expect([campusRead[0],campusRead[2]]).toEqual([[],[]]);

  await review(homepage,'Fictional Website School 0');
  await expect(website.getByText(/^\d+ sections? in the saved draft\.$/)).toBeVisible();
  await expect(website.getByRole('link',{name:'Open homepage content and preview',exact:true}))
    .toHaveAttribute('href','/workspace/'+homepage+'/homepage-content');
  await expect(campuses.getByRole('link',{name:'Open campus directory',exact:true})).toHaveCount(0);
  await expect(academics.getByRole('link',{name:'Open academic setup',exact:true})).toHaveCount(0);
  const homepageRead=await observed();
  expect(homepageRead[2].map(({school,method,operation})=>({school,method,operation})))
    .toEqual([{school:homepage,method:'GET',operation:undefined}]);
  expect(homepageRead.slice(0,2)).toEqual([[],[]]);

  // Membership in another school never carries the academic grant or exact year there.
  // Read-only campus membership also does not open this configuration overview.
  for(const denied of [path(campus)+'?year='+year,path(campusReader)]){
    await page.goto(denied);
    await expect(page.getByRole('heading',{name:'This page isn’t available.',exact:true})).toBeVisible();
    await expect(page.getByRole('heading',{name:'Review school setup',exact:true})).toHaveCount(0);
    expect(await observed()).toEqual([[],[],[]]);
  }
});

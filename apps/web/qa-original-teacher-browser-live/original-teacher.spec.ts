import {expect,test,type BrowserContext,type Page,type Request} from '@playwright/test';

const base='http://localhost:3000',issuer='http://localhost:8081';
const cedar='ab100000-0000-4000-8000-000000000001',willow='ab100000-0000-4000-8000-000000000002';
const id=(kind:number,n:number)=>'a1830000-0000-4000-800'+kind+'-'+String(n).padStart(12,'0');
const year=id(1,1),term=id(2,1),cls=id(3,1),sibling=id(3,3);
const own='Synthetic Original Patterns',peer='Synthetic Peer Geometry',foreign='Synthetic Willow Private Class';
const oldObjective='Compare repeating patterns',newObjective='Explain growing patterns';
const title='genuine original assigned teacher checks a date and saves two private immutable lesson revisions';
const weekly=(school=cedar,y=year,c=cls,t?:string)=>'/workspace/'+school+'/my-regular-timetable?'+new URLSearchParams({year:y,class:c,...(t?{term:t}:{})});
const day=(school=cedar,y=year,c=cls,t=term)=>'/workspace/'+school+'/my-regular-timetable/day/'+y+'/'+c+'/'+t;
const plan='/workspace/'+cedar+'/my-regular-timetable/lesson-plan';
function password(name:string){
 const p=process.env[name];if(!p||!/^[a-f0-9]{40}$/.test(p))throw new Error('Missing disposable fixture password.');return p;
}
function dateFromFixture(){
 const d=process.env.EDUVERSE_ORIGINAL_TEACHER_DAY;
 if(!d||!/^\d{4}-\d{2}-\d{2}$/.test(d)||d.length!==10)throw new Error('Missing exact fixture date.');
 const utc=new Date(d+'T00:00:00Z');
 if(!Number.isFinite(utc.getTime())||utc.toISOString().slice(0,10)!==d||utc.getUTCDay()!==2)throw new Error('Unexpected fixture weekday.');
 // Relative arithmetic only on the exact database-selected date, not a device clock.
 return {selected:d,neighbor:new Date(utc.getTime()+86400000).toISOString().slice(0,10)};
}
async function login(page:Page,context:BrowserContext,username:string,p:string){
 await page.goto('/workspace');
 await page.getByRole('button',{name:'Continue to school sign-in',exact:true}).click();
 await expect.poll(()=>new URL(page.url()).origin===issuer).toBe(true);
 expect(new URL(page.url()).pathname.startsWith('/realms/eduverse/')).toBe(true);
 await page.locator('#username').fill(username);await page.locator('#password').fill(p);
 await page.locator('#kc-login').click();
 await expect(page.getByRole('heading',{name:'Choose a school',exact:true})).toBeVisible();
 const session=(await context.cookies(base)).filter(c=>c.name==='eduverse-session');
 expect(session.length===1&&session[0]?.httpOnly===true).toBe(true);
 await expect(page.getByRole('link',{name:/Cedar School/})).toHaveCount(1);
 await expect(page.getByRole('link',{name:/Willow School/})).toHaveCount(0);
}
function lacks(text:string,items:string[]){
 expect(items.some(v=>text.includes(v))).toBe(false);
}
async function denied(page:Page,path:string,items:string[]){
 const result=await page.goto(path);
 expect(result?.status()===404&&new URL(result.url()).origin===base).toBe(true);
 expect(result?.headers()['cache-control']).toContain('no-store');
 if(!result)throw new Error('Missing exact private denial.');
 lacks(await result.text(),items);
 lacks(await page.locator('body').innerText(),items);
 await expect(page.getByRole('button',{name:'Save reviewed draft',exact:true})).toHaveCount(0);
}
async function selectTerm(page:Page,subject:string,foreignSubject:string){
 const answer=await page.goto(weekly());
 expect(answer?.status()).toBe(200);expect(answer?.headers()['cache-control']).toContain('no-store');
 const link=page.getByRole('link',{name:'View my regular periods for Synthetic Teacher Term',exact:true});
 await expect(link).toHaveAttribute('href',weekly(cedar,year,cls,term));
 await link.click();await expect(page).toHaveURL(base+weekly(cedar,year,cls,term));
 const region=page.getByRole('region',{name:'Your recorded regular periods',exact:true});
 await expect(region.getByRole('listitem')).toHaveCount(1);
 await expect(region.getByText(new RegExp('^'+subject+' \\('))).toBeVisible();
 lacks(await page.locator('main').innerText(),[foreignSubject,foreign]);
 return region;
}
async function dateView(page:Page,subject:string,foreignSubject:string,selected:string,neighbor?:string){
 await page.getByRole('link',{name:'Check my regular periods for a date',exact:true}).click();
 await expect(page).toHaveURL(base+day());
 const input=page.getByLabel('School-local date',{exact:true});
 await expect(input).toHaveValue('');
 await expect(page.getByRole('heading',{name:/Recorded regular periods for/})).toHaveCount(0);
 await input.fill(selected);await page.getByRole('button',{name:'Check regular periods',exact:true}).click();
 const region=page.getByRole('region',{name:'Recorded regular periods for '+selected,exact:true});
 await expect(region.getByRole('listitem')).toHaveCount(1);
 await expect(region.getByText(new RegExp('^'+subject+' \\('))).toBeVisible();
 lacks(await page.locator('main').innerText(),[foreignSubject,foreign]);
 if(neighbor){
  await input.fill(neighbor);await page.getByRole('button',{name:'Check regular periods',exact:true}).click();
  await expect(page.getByText('No own regular periods were returned for this exact class, term and date. This does not establish that you have no other scheduled duties.',{exact:true})).toBeVisible();
  await expect(page.getByRole('region',{name:'Recorded regular periods for '+neighbor,exact:true}).getByRole('listitem')).toHaveCount(0);
 }
 await page.getByRole('link',{name:'Back to my regular periods',exact:true}).click();
 await expect(page).toHaveURL(base+weekly(cedar,year,cls,term));
}
async function openPlan(page:Page,selected:string){
 const link=page.getByRole('link',{name:'Plan this original assigned lesson',exact:true});
 await expect(link).toHaveCount(1);
 await link.click();
 await expect(page.getByRole('heading',{name:'My original assigned lesson plan',exact:true})).toBeVisible();
 const current=new URL(page.url());
 expect(current.origin===base&&current.pathname===plan&&current.searchParams.has('selection')&&!current.searchParams.has('date')).toBe(true);
 await expect(page.getByRole('form',{name:'Write a private lesson draft',exact:true})).toHaveCount(0);
 await page.getByLabel('School date',{exact:true}).fill(selected);
 await page.getByRole('button',{name:'Open dated plan',exact:true}).click();
 await expect(page.getByText('No saved draft was returned for this exact original period.',{exact:true})).toBeVisible();
 const url=new URL(page.url());
 expect(url.origin===base&&url.pathname===plan&&url.searchParams.get('date')===selected&&url.searchParams.has('selection')).toBe(true);
 return url.pathname+url.search; // Opaque ticket retained in this test only; no raw output.
}
async function save(page:Page,revision:number,objective:string,activity:string,wrap:string){
 const edit=page.getByRole('form',{name:'Write a private lesson draft',exact:true});
 await expect(edit.getByLabel('Objective',{exact:true})).toBeEnabled();
 await edit.getByLabel('Objective',{exact:true}).fill(objective);
 await edit.getByLabel('Activity 1',{exact:true}).fill(activity);
 await edit.getByLabel('Wrap-up (optional)',{exact:true}).fill(wrap);
 await edit.getByRole('button',{name:'Review exact draft',exact:true}).click();
 const confirm=page.getByRole('form',{name:'Confirm exact lesson draft',exact:true});
 await expect(confirm.getByText(objective,{exact:false})).toBeVisible();
 const submit=confirm.getByRole('button',{name:'Save reviewed draft',exact:true});
 await expect(submit).toBeDisabled();
 await confirm.getByRole('checkbox',{name:'Confirm this exact draft',exact:true}).check();
 let posts=0;
 const observe=(request:Request)=>{const url=new URL(request.url());if(request.method()==='POST'&&url.origin===base&&url.pathname===plan)posts++;};
 page.on('request',observe);
 try{
  await submit.click();
  await expect(page.getByRole('status').filter({hasText:'Draft revision '+revision+' saved and verified for this original assigned period. Reload to see the current plan.'})).toBeVisible();
  await expect(page.getByRole('button',{name:'Save reviewed draft',exact:true})).toHaveCount(0);
  await page.getByRole('link',{name:'Reload exact plan',exact:true}).click();
  await expect(page.getByRole('heading',{name:'Latest saved draft · Revision '+revision,exact:true})).toBeVisible();
  await expect(page.getByText(objective,{exact:false})).toBeVisible();
  await expect(page.getByRole('list',{name:'Ordered activities',exact:true}).getByRole('listitem')).toHaveText(activity);
  expect(posts).toBe(1);
 }finally{page.off('request',observe);}
}
test(title,async({browser})=>{
 if(process.env.EDUVERSE_ORIGINAL_TEACHER_SIGNED_BROWSER!=='1')throw new Error('Independent disposable teacher launcher required.');
 const {selected,neighbor}=dateFromFixture();
 const a=await browser.newContext({baseURL:base}),b=await browser.newContext({baseURL:base});
 try{
  const teacher=await a.newPage(),other=await b.newPage();
  await login(teacher,a,'synthetic-registrar',password('EDUVERSE_SMOKE_PASSWORD'));
  await selectTerm(teacher,own,peer);
  await dateView(teacher,own,peer,selected,neighbor);
  const held=await openPlan(teacher,selected);
  await save(teacher,1,oldObjective,'Sort three patterns','');
  await save(teacher,2,newObjective,'Compare two patterns','Describe the rule');
  lacks(await teacher.locator('main').innerText(),[oldObjective,peer,foreign]);
  const fresh=await teacher.reload();
  expect(fresh?.status()).toBe(200);expect(fresh?.headers()['cache-control']).toContain('no-store');
  await expect(teacher.getByRole('heading',{name:'Latest saved draft · Revision 2',exact:true})).toBeVisible();
  await expect(teacher.getByText(newObjective,{exact:false})).toBeVisible();

  await login(other,b,'synthetic-platform-operator',password('EDUVERSE_SMOKE_OPERATOR_PASSWORD'));
  await selectTerm(other,peer,own);
  await dateView(other,peer,own,selected);
  await openPlan(other,selected);
  lacks(await other.locator('main').innerText(),[oldObjective,newObjective,own,foreign]);
  // Even another assigned teacher with the same role cannot use A's sealed
  // original period selection. No forged tokens or shared browser sessions.
  await denied(other,held,[oldObjective,newObjective,own]);
  await denied(other,weekly(cedar,year,sibling,term),[oldObjective,newObjective,'Synthetic Unassigned Teacher Class']);
  await denied(other,day(willow,id(1,2),id(3,2),id(2,2))+'?on='+selected,[oldObjective,newObjective,foreign]);
 }finally{await Promise.all([a.close(),b.close()]);}
});

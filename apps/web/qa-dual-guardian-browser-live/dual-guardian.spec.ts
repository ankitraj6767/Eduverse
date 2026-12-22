import {expect,test,type Page,type BrowserContext,type Request} from '@playwright/test';

const base='http://localhost:3000',issuer='http://localhost:8081';
const cedar='ab100000-0000-4000-8000-000000000001',willow='ab100000-0000-4000-8000-000000000002';

function disposablePassword(name:string){
  const value=process.env[name];
  if(!value||!/^[a-f0-9]{40}$/.test(value))throw new Error('Missing exact disposable fixture password.');
  return value;
}
async function signedIn(context:BrowserContext){
  const cookies=await context.cookies(base);
  const session=cookies.filter(cookie=>cookie.name==='eduverse-session');
  expect(session.length===1&&session[0]?.httpOnly===true).toBe(true);
}
async function keycloakSignIn(page:Page,username:string,password:string,button:string){
  await page.getByRole('button',{name:button,exact:true}).click();
  await expect.poll(()=>new URL(page.url()).origin===issuer).toBe(true);
  expect(new URL(page.url()).pathname.startsWith('/realms/eduverse/')).toBe(true);
  await page.locator('#username').fill(username);
  await page.locator('#password').fill(password);
  await page.locator('#kc-login').click();
}
const title='two genuine guardians retain separate branded school access after one exact relationship is revoked';
const profiles=[
 {id:cedar,slug:'cedar-school',name:'Cedar School',brand:'#164E63',child:'Synthetic Cedar Linked Learner',peer:'Synthetic Cedar Unlinked Peer',
  username:'synthetic-cedar-guardian',password:'EDUVERSE_SMOKE_CEDAR_GUARDIAN_PASSWORD'},
 {id:willow,slug:'willow-school',name:'Willow School',brand:'#4C1D95',child:'Synthetic Willow Linked Learner',peer:'Synthetic Willow Unlinked Peer',
  username:'synthetic-willow-guardian',password:'EDUVERSE_SMOKE_WILLOW_GUARDIAN_PASSWORD'}
] as const;
type Profile=typeof profiles[number];
const manage='/workspace/'+cedar+'/students/af220000-0000-4000-8000-000000000001/guardians';
const names=profiles.flatMap(p=>[p.child,p.peer]);
function exclude(body:string,allowed?:string){
  expect(names.filter(name=>name!==allowed).some(name=>body.includes(name))).toBe(false);
}
async function signIn(page:Page,context:BrowserContext,username:string,password:string){
  await page.goto('/workspace');
  await keycloakSignIn(page,username,password,'Continue to school sign-in');
  await expect(page.getByRole('heading',{name:'Choose a school',exact:true})).toBeVisible();
  await signedIn(context);
}
async function privatePage(page:Page,path:string,status:number,allowed?:string){
  const response=await page.goto(path);
  expect(response?.status()===status&&response.url()===base+path).toBe(true);
  expect(response?.headers()['cache-control']).toContain('no-store');
  if(!response)throw new Error('Missing exact private response.');
  exclude(await response.text(),allowed);
  exclude(await page.locator('body').innerText(),allowed);
}
async function publicHome(page:Page,profile:Profile){
  const path='/schools/'+profile.slug,response=await page.goto(path);
  expect(response?.status()===200&&response.url()===base+path).toBe(true);
  await expect(page.getByRole('heading',{level:1})).toHaveText(profile.name);
  if(!response)throw new Error('Missing exact public school response.');
  exclude(await response.text());exclude(await page.locator('body').innerText());
}
async function verifyPrivate(page:Page,profile:Profile,other:Profile,linked:boolean){
  await privatePage(page,'/workspace',200);
  await expect(page.getByRole('link',{name:new RegExp(profile.name)})).toHaveAttribute('href','/workspace/'+profile.id);
  await expect(page.getByRole('link',{name:new RegExp(other.name)})).toHaveCount(0);
  await privatePage(page,'/workspace/'+profile.id,200);
  await expect(page.getByRole('heading',{name:'School workspace',exact:true})).toBeVisible();
  await expect(page.getByRole('main').locator('[data-workspace-accent] circle')).toHaveAttribute('fill',profile.brand);
  await privatePage(page,'/workspace/'+profile.id+'/my-children',200,linked?profile.child:undefined);
  const roster=page.getByRole('region',{name:'Linked students',exact:true});
  if(linked){
    await expect(roster.getByRole('listitem')).toHaveCount(1);
    await expect(roster.getByText(profile.child,{exact:true})).toBeVisible();
  }else{
    await expect(roster.getByRole('listitem')).toHaveCount(0);
    await expect(roster.getByText('No students are linked to your account in this school.',{exact:true})).toBeVisible();
  }
  await privatePage(page,'/workspace/'+other.id,404);
  await expect(page.locator('[data-workspace-accent]')).toHaveCount(0);
  await privatePage(page,'/workspace/'+other.id+'/my-children',404);
}
test(title,async({browser})=>{
  if(process.env.EDUVERSE_DUAL_GUARDIAN_SIGNED_BROWSER!=='1')throw new Error('Independent signed launcher required.');
  const registrarPassword=disposablePassword('EDUVERSE_SMOKE_PASSWORD');
  const cedarPassword=disposablePassword(profiles[0].password),willowPassword=disposablePassword(profiles[1].password);
  expect(new Set([registrarPassword,cedarPassword,willowPassword]).size===3).toBe(true);
  const staff=await browser.newContext({baseURL:base});
  const cedarContext=await browser.newContext({baseURL:base});
  const willowContext=await browser.newContext({baseURL:base});
  const anonymous=await browser.newContext({baseURL:base});
  try{
    const registrar=await staff.newPage(),c=await cedarContext.newPage(),w=await willowContext.newPage(),visitor=await anonymous.newPage();
    await publicHome(visitor,profiles[0]);await publicHome(visitor,profiles[1]);
    expect((await anonymous.cookies(base)).some(cookie=>cookie.name==='eduverse-session')).toBe(false);
    await signIn(c,cedarContext,profiles[0].username,cedarPassword);
    await signIn(w,willowContext,profiles[1].username,willowPassword);
    await verifyPrivate(c,profiles[0],profiles[1],true);
    await verifyPrivate(w,profiles[1],profiles[0],true);
    await signIn(registrar,staff,'synthetic-registrar',registrarPassword);
    await expect(registrar.getByRole('link',{name:/Willow School/})).toHaveCount(0);
    expect((await registrar.goto(manage))?.status()).toBe(200);
    const links=registrar.getByRole('region',{name:'Linked guardian accounts',exact:true});
    const relationship=links.getByRole('listitem');
    await expect(relationship).toHaveCount(1);
    await relationship.getByText('Revoke access',{exact:true}).click();
    const revoke=relationship.getByRole('form',{name:/^Revoke guardian /});
    await revoke.getByRole('checkbox',{name:'Confirm removing this guardian’s access',exact:true}).check();
    let posts=0;
    const observe=(request:Request)=>{if(request.method()==='POST'&&request.url()===base+manage)posts++;};
    registrar.on('request',observe);
    try{
      await revoke.getByRole('button',{name:'Confirm revoke',exact:true}).click();
      await expect(links.getByText('No active guardian accounts are listed on this page.',{exact:true})).toBeVisible();
      const saved=await registrar.reload();
      expect(saved?.status()).toBe(200);expect(saved?.headers()['cache-control']).toContain('no-store');
      await expect(relationship).toHaveCount(0);expect(posts).toBe(1);
    }finally{registrar.off('request',observe);}
    // Reuse both signed sessions: no permission cache masking the changed relationship.
    await verifyPrivate(c,profiles[0],profiles[1],false);
    await verifyPrivate(w,profiles[1],profiles[0],true);
    for(const page of [c,w,visitor]){
      await publicHome(page,profiles[0]);await publicHome(page,profiles[1]);
    }
    await signedIn(cedarContext);await signedIn(willowContext);
    expect((await anonymous.cookies(base)).some(cookie=>cookie.name==='eduverse-session')).toBe(false);
  }finally{await Promise.all([staff.close(),cedarContext.close(),willowContext.close(),anonymous.close()]);}
});

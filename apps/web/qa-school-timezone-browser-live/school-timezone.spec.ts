import {expect,test,type Page,type BrowserContext,type Request} from '@playwright/test';
import {writeFileSync} from 'node:fs';
import {join} from 'node:path';
const base='http://localhost:3000',issuer='http://localhost:8081';
const profiles=[
 {id:'ab100000-0000-4000-8000-000000000001',slug:'cedar-school',name:'Cedar School',color:'#164e63',zone:'Asia/Kolkata',locale:'en-IN'},
 {id:'ab100000-0000-4000-8000-000000000002',slug:'willow-school',name:'Willow School',color:'#4c1d95',zone:'Europe/London',locale:'en-GB'}
] as const;
type Profile=typeof profiles[number];
const proposed='Asia/Dhaka';
const title='genuine school manager reviews one timezone-only change with tenant isolation';
type Phase='context'|'login-cedar'|'login-willow'|'login-cedar-peer'|'login-willow-peer'|'initial'|'review'|'confirm'|'saved'|'denials'|'public'|'final';
function phase(value:Phase){
  const dir=process.env.TMPDIR;
  if(!dir||!/^\/tmp\/eduverse-school-timezone-browser\.[A-Za-z0-9]+$/.test(dir))throw Error('Missing private synthetic scratch.');
  writeFileSync(join(dir,'school-timezone-browser.phase'),value+'\n',{mode:0o600});
}
function password(name:string){
  const value=process.env[name];
  if(!value||!/^[a-f0-9]{40}$/.test(value))throw Error('Missing exact disposable identity password.');
  return value;
}
const route=(p:Profile)=>'/workspace/'+p.id+'/branding';
async function login(page:Page,context:BrowserContext,username:string,secret:string,p:Profile){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in',exact:true}).click();
  await expect.poll(()=>new URL(page.url()).origin===issuer).toBe(true);
  expect(new URL(page.url()).pathname.startsWith('/realms/eduverse/')).toBe(true);
  await page.locator('#username').fill(username);
  await page.locator('#password').fill(secret);
  await page.locator('#kc-login').click();
  await expect(page.getByRole('heading',{name:'Choose a school',exact:true})).toBeVisible();
  for(const profile of profiles){
    const link=page.getByRole('link',{name:new RegExp(profile.name)});
    await expect(link).toHaveCount(profile===p?1:0);
    if(profile===p)await expect(link).toHaveAttribute('href','/workspace/'+p.id);
  }
  const session=(await context.cookies(base)).filter(cookie=>cookie.name==='eduverse-session');
  expect(session.length===1&&session[0]?.httpOnly===true).toBe(true);
}
function noPrivate(body:string){
  expect(body.includes('Private Cedar timezone canary')||body.includes('Private Willow timezone canary')).toBe(false);
}
async function pageForBrand(page:Page,p:Profile){
  const response=await page.goto(route(p));
  expect(response?.status()===200&&response.url()===base+route(p)).toBe(true);
  expect(response?.headers()['cache-control']).toContain('no-store');
  if(!response)throw Error('Missing exact private branding page.');
  noPrivate(await response.text());noPrivate(await page.locator('body').innerText());
  await expect(page.getByRole('heading',{name:'Branding settings',exact:true})).toBeVisible();
  return page.getByRole('form',{name:'School branding',exact:true});
}
async function assertBrand(page:Page,p:Profile,zone:string,revision:string){
  const form=await pageForBrand(page,p);
  await expect(form.getByLabel('School display name',{exact:true})).toHaveValue(p.name);
  await expect(form.getByLabel('Brand color',{exact:true})).toHaveValue(p.color);
  await expect(form.getByLabel('Timezone',{exact:true})).toHaveValue(zone);
  await expect(form.getByLabel('Language tag',{exact:true})).toHaveValue(p.locale);
  await expect(form.getByRole('checkbox',{name:'Publish public school page',exact:true})).toBeChecked();
  await expect(form.locator('input[name="expectedRevision"]')).toHaveValue(revision);
  return form;
}
async function deny(page:Page,p:Profile){
  const response=await page.goto(route(p));
  expect(response?.status()===404&&response.url()===base+route(p)).toBe(true);
  expect(response?.headers()['cache-control']).toContain('no-store');
  if(!response)throw Error('Missing exact private denial.');
  const html=await response.text();noPrivate(html);
  expect(html.includes(proposed)||html.includes(p.zone)).toBe(false);
  await expect(page.getByRole('form',{name:'School branding',exact:true})).toHaveCount(0);
}
async function publicHome(page:Page,p:Profile){
  const response=await page.goto('/schools/'+p.slug);
  expect(response?.status()===200&&response.url()===base+'/schools/'+p.slug).toBe(true);
  await expect(page.getByRole('heading',{level:1})).toHaveText(p.name);
  if(!response)throw Error('Missing exact public page.');
  noPrivate(await response.text());noPrivate(await page.locator('body').innerText());
}
test(title,async({browser})=>{
  if(process.env.EDUVERSE_SCHOOL_TIMEZONE_SIGNED_BROWSER!=='1')throw Error('Independent signed launcher required.');
  phase('context');
  const passwords=['EDUVERSE_SMOKE_PASSWORD','EDUVERSE_SMOKE_OPERATOR_PASSWORD','EDUVERSE_SMOKE_INVITE_PASSWORD','EDUVERSE_SMOKE_OWNER_PASSWORD'].map(password);
  expect(new Set(passwords).size===4).toBe(true);
  const contexts=await Promise.all(Array.from({length:5},()=>browser.newContext({baseURL:base})));
  try{
    const pages=await Promise.all(contexts.map(context=>context.newPage()));
    const c=pages[0]!,w=pages[1]!,cp=pages[2]!,wp=pages[3]!,publicPage=pages[4]!;
    const [cedar,willow]=profiles;
    phase('login-cedar');await login(c,contexts[0]!,'synthetic-registrar',passwords[0]!,cedar);
    phase('login-willow');await login(w,contexts[1]!,'synthetic-platform-operator',passwords[1]!,willow);
    phase('login-cedar-peer');await login(cp,contexts[2]!,'synthetic-new-member',passwords[2]!,cedar);
    phase('login-willow-peer');await login(wp,contexts[3]!,'synthetic-school-owner',passwords[3]!,willow);
    phase('initial');
    await publicHome(publicPage,cedar);await publicHome(publicPage,willow);
    await deny(cp,cedar);await deny(wp,willow);await deny(c,willow);await deny(w,cedar);
    await assertBrand(w,willow,willow.zone,'0');
    const form=await assertBrand(c,cedar,cedar.zone,'0');
    const zone=form.getByLabel('Timezone',{exact:true});
    const save=form.getByRole('button',{name:'Save branding',exact:true});
    await expect(save).toBeEnabled();
    let posts=0;const observe=(request:Request)=>{if(request.method()==='POST'&&request.url()===base+route(cedar))posts++;};
    c.on('request',observe);
    try{
      phase('review');await zone.fill(proposed);
      const review=form.getByRole('region',{name:'Review the school timezone change',exact:true});
      await expect(review).toBeVisible();
      await expect(review.getByText(cedar.zone,{exact:true})).toBeVisible();
      await expect(review.getByText(proposed,{exact:true})).toBeVisible();
      const confirm=review.getByRole('checkbox',{name:'Confirm this school timezone change',exact:true});
      await expect(confirm).not.toBeChecked();await expect(save).toBeDisabled();
      expect(posts).toBe(0);
      // The review is explicitly invalidated if the value changes again.
      await confirm.check();await expect(save).toBeEnabled();
      await zone.fill('Asia/Kathmandu');
      await expect(confirm).not.toBeChecked();await expect(save).toBeDisabled();
      await zone.fill(proposed);await expect(confirm).not.toBeChecked();expect(posts).toBe(0);
      phase('confirm');await confirm.check();await expect(save).toBeEnabled();await save.click();
      phase('saved');
      await expect(form.getByRole('status')).toHaveText('Branding settings saved.');
      await assertBrand(c,cedar,proposed,'1');
      expect(posts).toBe(1);
    }finally{c.off('request',observe);}
    phase('denials');
    await assertBrand(w,willow,willow.zone,'0');
    await deny(cp,cedar);await deny(wp,willow);await deny(c,willow);await deny(w,cedar);
    await assertBrand(c,cedar,proposed,'1');
    phase('public');await publicHome(publicPage,cedar);await publicHome(publicPage,willow);
    expect((await contexts[4]!.cookies(base)).some(cookie=>cookie.name==='eduverse-session')).toBe(false);
    phase('final');
  }finally{await Promise.all(contexts.map(context=>context.close()));}
});

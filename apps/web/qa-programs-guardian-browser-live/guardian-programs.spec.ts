import {expect,test,type Page,type BrowserContext,type Request} from '@playwright/test';

const base='http://localhost:3000',issuer='http://localhost:8081';
const cedar='ab100000-0000-4000-8000-000000000001',willow='ab100000-0000-4000-8000-000000000002';
const child='a1260000-0000-4000-8000-000000000001';
const childName='Synthetic Programs Linked Child',peer='Synthetic Programs Unlinked Peer',foreign='Synthetic Programs Foreign Child';
const manage='/workspace/'+cedar+'/students/'+child+'/guardians',join='/join-school?school='+cedar;
const title="genuine linked guardian sees only each school's published Programs and retains public views after link revocation";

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
function privateDataAbsent(body:string){
  expect([childName,peer,foreign,'Cedar unpublished synthetic draft','Willow unpublished synthetic draft',
    'Cedar unpublished marker','Willow unpublished marker','Private synthetic text'].some(value=>body.includes(value))).toBe(false);
}
async function publicPrograms(page:Page,school:'Cedar'|'Willow'){
  const slug=school.toLowerCase()+'-school',home='/schools/'+slug,path=home+'/academic-programs';
  expect((await page.goto(home))?.status()).toBe(200);
  const link=page.getByRole('link',{name:'Academic programs',exact:true});
  await expect(link).toHaveAttribute('href',path);
  await link.click();await expect(page).toHaveURL(base+path);
  const reply=await page.reload();
  expect(reply?.status()).toBe(200);expect(reply?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByRole('heading',{level:1})).toHaveText(school+' Synthetic Programs');
  await expect(page.getByRole('heading',{level:3})).toHaveText(school+' synthetic course');
  await expect(page.getByText(school+' published neutral overview',{exact:true})).toBeVisible();
  await expect(page.getByRole('link',{name:'Back to school home',exact:true})).toHaveAttribute('href',home);
  const other=school==='Cedar'?'Willow':'Cedar';
  await expect(page.getByRole('heading',{name:other+' Synthetic Programs',exact:true})).toHaveCount(0);
  privateDataAbsent(await page.locator('main').innerText());
  if(!reply)throw new Error('Missing exact public reload');
  privateDataAbsent(await reply.text());
  return await page.locator('main').innerText();
}
async function deniedPrivate(page:Page,path:string){
  const response=await page.goto(path);
  expect(response?.status()===404&&response.url()===base+path).toBe(true);
  expect(response?.headers()['cache-control']).toContain('no-store');
  privateDataAbsent(await page.locator('body').innerText());
  if(!response)throw new Error('Missing exact private denial');
  privateDataAbsent(await response.text());
}

test(title,async({browser})=>{
  if(process.env.EDUVERSE_PROGRAMS_SIGNED_BROWSER!=='1')throw new Error('Independent signed Programs launcher required.');
  const registrarPassword=disposablePassword('EDUVERSE_SMOKE_PASSWORD');
  const guardianPassword=disposablePassword('EDUVERSE_SMOKE_ADMISSION_GUARDIAN_PASSWORD');
  const anonymous=await browser.newContext({baseURL:base});
  const staff=await browser.newContext({baseURL:base});
  const guardian=await browser.newContext({baseURL:base});
  try{
    const visitor=await anonymous.newPage(),registrar=await staff.newPage(),family=await guardian.newPage();
    const cedarPublic=await publicPrograms(visitor,'Cedar'),willowPublic=await publicPrograms(visitor,'Willow');
    expect((await anonymous.cookies(base)).some(cookie=>cookie.name==='eduverse-session')).toBe(false);

    await registrar.goto('/workspace');
    await keycloakSignIn(registrar,'synthetic-registrar',registrarPassword,'Continue to school sign-in');
    await expect(registrar.getByRole('heading',{name:'Choose a school'})).toBeVisible();
    await signedIn(staff);
    await expect(registrar.getByRole('link',{name:/Willow School/})).toHaveCount(0);
    expect((await registrar.goto(manage))?.status()).toBe(200);
    const links=registrar.getByRole('region',{name:'Linked guardian accounts',exact:true});
    await expect(links.getByText('No active guardian accounts are listed on this page.',{exact:true})).toBeVisible();
    const issue=registrar.getByRole('form',{name:'Issue guardian invitation',exact:true});
    await expect(issue.getByLabel('Verified account email',{exact:true})).toBeEnabled();
    await issue.getByLabel('Verified account email',{exact:true}).fill('admission-guardian@example.test');
    await issue.getByRole('button',{name:'Create invitation',exact:true}).click();
    const privateCode=registrar.getByLabel('Private invitation code',{exact:true});
    await expect(privateCode).toBeVisible();
    const code=await privateCode.inputValue();
    // Never print the one-use credential or compare it to a logged expected value.
    expect(code.length>0&&code.length<512).toBe(true);

    await family.goto(join);
    await expect(family.getByRole('form',{name:'Use a school invitation',exact:true})).toHaveCount(0);
    await keycloakSignIn(family,'synthetic-admission-guardian',guardianPassword,'Sign in to use an invitation');
    const joinForm=family.getByRole('form',{name:'Use a school invitation',exact:true});
    await expect(joinForm).toBeVisible();
    await signedIn(guardian);
    expect(new URL(family.url()).origin===base&&new URL(family.url()).pathname+new URL(family.url()).search===join).toBe(true);
    await family.goto('/workspace');
    await expect(family.getByRole('heading',{name:'No schools are linked yet',exact:true})).toBeVisible();
    await deniedPrivate(family,'/workspace/'+cedar+'/my-children');
    expect((await publicPrograms(family,'Cedar'))===cedarPublic).toBe(true);

    await family.goto(join);
    await expect(joinForm.getByLabel('School ID',{exact:true})).toHaveValue(cedar);
    await joinForm.getByLabel('Invitation code',{exact:true}).fill(code);
    await joinForm.getByRole('button',{name:'Join school',exact:true}).click();
    await expect(family.getByRole('heading',{name:'Choose a school',exact:true})).toBeVisible();
    expect(new URL(family.url()).searchParams.get('joined')===cedar).toBe(true);
    await expect(family.getByRole('link',{name:/Cedar School/})).toHaveCount(1);
    await expect(family.getByRole('link',{name:/Willow School/})).toHaveCount(0);

    const children='/workspace/'+cedar+'/my-children';
    const linked=await family.goto(children);
    expect(linked?.status()).toBe(200);expect(linked?.headers()['cache-control']).toContain('no-store');
    const roster=family.getByRole('region',{name:'Linked students',exact:true});
    await expect(roster.getByRole('listitem')).toHaveCount(1);
    await expect(roster.getByText(childName,{exact:true})).toBeVisible();
    await expect(family.getByText(peer,{exact:true})).toHaveCount(0);
    await expect(family.getByText(foreign,{exact:true})).toHaveCount(0);

    // Public access intentionally does not depend on school membership.
    expect((await publicPrograms(family,'Cedar'))===cedarPublic).toBe(true);
    expect((await publicPrograms(family,'Willow'))===willowPublic).toBe(true);
    for(const school of [cedar,willow]){
      await deniedPrivate(family,'/workspace/'+school+'/academic-programs-draft');
      await deniedPrivate(family,'/workspace/'+school+'/academic-programs-publication');
    }
    await deniedPrivate(family,'/workspace/'+willow+'/my-children');
    await deniedPrivate(family,'/workspace/'+cedar+'/students/a1260000-0000-4000-8000-000000000002');

    expect((await registrar.reload())?.status()).toBe(200);
    const relationship=links.getByRole('listitem');
    await expect(relationship).toHaveCount(1);
    await relationship.getByText('Revoke access',{exact:true}).click();
    const revoke=relationship.getByRole('form',{name:/^Revoke guardian /});
    await revoke.getByRole('checkbox',{name:'Confirm removing this guardian’s access',exact:true}).check();
    let revokePosts=0;
    const observe=(request:Request)=>{if(request.method()==='POST'&&request.url()===base+manage)revokePosts++;};
    registrar.on('request',observe);
    try{
      await revoke.getByRole('button',{name:'Confirm revoke',exact:true}).click();
      await expect(links.getByText('No active guardian accounts are listed on this page.',{exact:true})).toBeVisible();
      const saved=await registrar.reload();
      expect(saved?.status()).toBe(200);expect(saved?.headers()['cache-control']).toContain('no-store');
      await expect(relationship).toHaveCount(0);expect(revokePosts).toBe(1);
    }finally{registrar.off('request',observe);}

    await family.goto('/workspace');
    await expect(family.getByRole('button',{name:'Sign out',exact:true})).toBeVisible();
    await expect(family.getByRole('link',{name:/Cedar School/})).toHaveAttribute('href','/workspace/'+cedar);
    expect((await family.goto(children))?.status()).toBe(200);
    await expect(roster.getByText('No students are linked to your account in this school.',{exact:true})).toBeVisible();
    await expect(family.getByText(childName,{exact:true})).toHaveCount(0);
    expect((await publicPrograms(family,'Cedar'))===cedarPublic).toBe(true);
    expect((await publicPrograms(family,'Willow'))===willowPublic).toBe(true);
    await signedIn(guardian);
  }finally{
    await Promise.all([anonymous.close(),staff.close(),guardian.close()]);
  }
});

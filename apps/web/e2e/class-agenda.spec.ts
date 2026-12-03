import {expect as standardExpect,test,type APIRequestContext,type Page} from '@playwright/test';
const expect=standardExpect.configure({timeout:20_000});
test.describe.configure({timeout:120_000,mode:'serial'});
test.use({timezoneId:'America/Los_Angeles'});
const school='f84a0000-0000-4000-8000-000000000001',year='f84a0000-0000-4000-8000-000000000002';
const cls='f84a0000-0000-4000-8000-000000000003';
const root='/workspace/'+school+'/academics';
const fixture='http://127.0.0.1:8024/health/class-agenda';
const set=(request:APIRequestContext,data:object)=>request.post(fixture,{data});
const calls=async(request:APIRequestContext)=>(await(await request.get(fixture)).json()).events;
async function login(page:Page){
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
}
async function openFromAcademicClass(page:Page){
  await page.goto(root+'?year='+year);
  await expect(page.getByRole('link',{name:/View roster/})).toHaveCount(0);
  const link=page.getByRole('link',{name:'Class agenda for Synthetic agenda class section A'});
  expect(await link.getAttribute('href')).not.toContain(cls);
  await link.click();
  await expect(page.getByRole('heading',{name:'Staff class agenda'})).toBeVisible();
}
async function dates(page:Page,from:string,to:string){
  await page.getByLabel('First school date',{exact:true}).fill(from);
  await page.getByLabel('Last school date',{exact:true}).fill(to);
  await page.getByRole('button',{name:'Show class agenda'}).click();
}

test('academic browse without roster permission opens exact range and keeps same identity/title in separate agenda sources',async({page,request})=>{
  await set(request,{mode:'visible',reset:true});await login(page);
  try{
    await page.setViewportSize({width:360,height:780});
    await openFromAcademicClass(page);
    expect(await calls(request)).toEqual([]);
    await expect(page.getByRole('heading',{name:'Published calendar'})).toHaveCount(0);
    await expect(page.getByLabel('First school date',{exact:true})).toHaveValue('');
    await expect(page.getByLabel('Last school date',{exact:true})).toHaveAttribute('max','2026-12-31');
    await dates(page,'2026-10-01','2026-11-01');
    await expect(page.getByRole('main').getByRole('alert')).toContainText('31 days inclusive');
    expect(await calls(request)).toEqual([]);
    await dates(page,'2026-11-27','2026-11-27');
    const calendar=page.getByRole('region',{name:'Published calendar'});
    const exams=page.getByRole('region',{name:'Published exams'});
    await expect(calendar.getByRole('heading',{name:'Assessment briefing'})).toBeVisible();
    await expect(exams.getByRole('heading',{name:'Assessment briefing'})).toBeVisible();
    await expect(calendar.getByText('2026-11-20',{exact:true})).toBeVisible();
    await expect(calendar.getByText('2026-11-29',{exact:true})).toBeVisible();
    await expect(exams.getByText('09:05',{exact:true})).toBeVisible();
    await expect(exams.getByText('10:20',{exact:true})).toBeVisible();
    await expect(page.getByText(/school timezone Asia\/Kolkata/)).toBeVisible();
    expect(await calls(request)).toEqual([{method:'GET',from:'2026-11-27',to:'2026-11-27'}]);
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(360);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('unavailable differs from visible empty, 50 rows are independently capped, and malformed content fails closed',async({page,request})=>{
  await set(request,{mode:'partial',reset:true});await login(page);
  try{
    await openFromAcademicClass(page);
    await dates(page,'2026-11-27','2026-11-27');
    await expect(page.getByText('Calendar information is unavailable.')).toBeVisible();
    await expect(page.getByText('No published exams for these dates.')).toBeVisible();
    const url=page.url();
    await set(request,{mode:'truncated'});
    const resp=await page.reload();
    expect(resp?.headers()['cache-control']).toContain('no-store');
    await expect(page.getByRole('region',{name:'Published calendar'}).getByRole('listitem')).toHaveCount(50);
    await expect(page.getByText(/Only the first 50 calendar entries/)).toBeVisible();
    await expect(page.getByText(/Only the first 50 exams/)).toHaveCount(0);
    await set(request,{mode:'invalid'});
    await page.reload();
    await expect(page.getByRole('main').getByRole('alert')).toContainText('No source results are shown');
    await expect(page.getByText('DO NOT DISPLAY SYNTHETIC ROOM')).toHaveCount(0);
    await expect(page.getByRole('region',{name:'Published calendar'})).toHaveCount(0);
    await expect(page.getByRole('region',{name:'Published exams'})).toHaveCount(0);
    const before=(await calls(request)).length;
    const foreign=url.replace(school,'4b015a56-bceb-48ae-bdcd-536e529ee9e6');
    expect((await page.goto(foreign))?.status()).toBe(404);
    expect((await calls(request)).length).toBe(before);
    await set(request,{mode:'wrong-grant'});
    expect((await page.goto(url))?.status()).toBe(404);
    expect((await calls(request)).length).toBe(before);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('move from a month of saved entries to an exact Day and a year-clipped Week in the same class',async({page,request})=>{
  await set(request,{mode:'visible',reset:true});await login(page);
  try{
    await page.setViewportSize({width:360,height:780});
    await openFromAcademicClass(page);
    const entry=page.url();
    const selection=new URL(entry).searchParams.get('selection');
    expect(selection).toBeTruthy();
    expect(await calls(request)).toEqual([]);
    const monthRead={method:'GET',from:'2026-11-01',to:'2026-11-30'};
    const dayRead={method:'GET',from:'2026-11-27',to:'2026-11-27'};
    const weekRead={method:'GET',from:'2026-12-29',to:'2026-12-31'};

    // Use the existing range control for a complete calendar month, not a separate Month feature.
    await dates(page,monthRead.from,monthRead.to);
    await expect(page.getByRole('region',{name:'Published calendar'}).getByRole('heading',{name:'Assessment briefing'})).toBeVisible();
    await expect(page.getByRole('region',{name:'Published exams'}).getByRole('heading',{name:'Assessment briefing'})).toBeVisible();
    expect(new URL(page.url()).searchParams.get('selection')).toBe(selection);
    expect(await calls(request)).toEqual([monthRead]);

    // Date controls have browser-specific accessibility roles; use their exact label.
    await page.getByLabel('Day or week start',{exact:true}).fill('2026-11-27');
    await page.getByRole('button',{name:'Show day'}).click();
    const day=page.getByRole('region',{name:'Day view'});
    await expect(day.getByRole('heading',{name:'Assessment briefing'})).toHaveCount(2);
    await expect(day.getByText('09:05',{exact:true})).toBeVisible();
    await expect(day.getByText('2026-11-20',{exact:true})).toHaveCount(0);
    await expect(day.getByText('2026-11-29',{exact:true})).toHaveCount(0);
    expect(new URL(page.url()).searchParams.get('selection')).toBe(selection);
    expect(await calls(request)).toEqual([monthRead,dayRead]);
    await page.getByLabel('Day or week start',{exact:true}).fill('2026-12-29');
    await page.getByRole('button',{name:'Show week'}).click();
    const week=page.getByRole('region',{name:'Week view'});
    await expect(week.getByText('No published entries from these sources.')).toHaveCount(3);
    await expect(week.getByRole('heading',{name:'2026-12-31',exact:true})).toBeVisible();
    await expect(week.getByRole('heading',{name:'2027-01-01',exact:true})).toHaveCount(0);
    const weekUrl=page.url();
    expect(new URL(weekUrl).searchParams.get('selection')).toBe(selection);
    expect(await calls(request)).toEqual([monthRead,dayRead,weekRead]);
    await set(request,{mode:'partial'});
    await page.reload();
    await expect(week.getByText('Calendar source not available for this workspace.')).toBeVisible();
    await expect(week.getByText('No entries shown; source coverage is incomplete.')).toHaveCount(3);
    await expect(week.getByText('No published entries from these sources.')).toHaveCount(0);
    expect(await page.evaluate(()=>document.documentElement.scrollWidth)).toBe(360);

    const exactReads=[monthRead,dayRead,weekRead,weekRead];
    expect(await calls(request)).toEqual(exactReads);
    const datesPanel=page.getByRole('region',{name:'Synthetic agenda class · A',exact:true});
    const outsideYear=new URL(weekUrl);
    outsideYear.searchParams.set('on','2027-01-01');
    await page.goto(outsideYear.href);
    await expect(datesPanel.getByRole('alert')).toContainText('Choose only one day or week start');
    await expect(page.getByRole('region',{name:'Week view',exact:true})).toHaveCount(0);
    expect(await calls(request)).toEqual(exactReads);

    const otherMemberSchool='4b015a56-bceb-48ae-bdcd-536e529ee9e6';
    const otherSchoolWeek=new URL(weekUrl);
    otherSchoolWeek.pathname=otherSchoolWeek.pathname.replace(school,otherMemberSchool);
    expect((await page.goto(otherSchoolWeek.href))?.status()).toBe(404);
    await expect(page.getByRole('region',{name:'Week view',exact:true})).toHaveCount(0);
    expect(await calls(request)).toEqual(exactReads);

    const mixed=new URL(entry);
    for(const [key,value] of Object.entries({view:'week',on:'2026-12-29',from:'2026-12-29',to:'2026-12-31'})){
      mixed.searchParams.set(key,value);
    }
    await page.goto(mixed.href);
    await expect(datesPanel.getByRole('alert')).toContainText('Choose only one day or week start');
    expect(await calls(request)).toEqual(exactReads);
  }finally{await set(request,{mode:'off',reset:true});}
});

test('ordinary staff opens only the selected class agenda from its weekly timetable',async({page,request})=>{
  await set(request,{mode:'visible',reset:true});await login(page);
  try{
    const timetable='/workspace/'+school+'/timetable';
    const term='f84a0000-0000-4000-8000-000000000005';
    const exactSchedule=new URLSearchParams({year,class:cls,term});
    const linkName='Check this class’s calendar and exams';
    await page.goto(timetable+'?year='+year);
    await expect(page.getByRole('link',{name:linkName,exact:true})).toHaveCount(0);

    await page.goto(timetable+'?'+exactSchedule);
    await expect(page.getByRole('region',{name:'Weekly timetable periods'}).getByText('ART · Synthetic art')).toBeVisible();
    await expect(page.getByRole('link',{name:/View roster/})).toHaveCount(0);
    const open=page.getByRole('link',{name:linkName,exact:true});
    await expect(open).toBeVisible();
    const href=await open.getAttribute('href');
    expect(href).toMatch(/^\/workspace\/[^/]+\/academics\/class-agenda\?selection=/);
    expect(href).not.toContain(cls);
    expect(href).not.toContain(term);
    await open.focus();
    expect(await calls(request)).toEqual([]);
    await open.press('Enter');
    await expect(page.getByRole('heading',{name:'Staff class agenda'})).toBeVisible();
    await expect(page.getByRole('heading',{name:'Synthetic agenda class · A',exact:true})).toBeVisible();
    await expect(page.getByRole('link',{name:'Back to this class roster'})).toHaveCount(0);
    const dayInput=page.getByLabel('Day or week start',{exact:true});
    await expect(dayInput).toHaveValue('');
    expect(await calls(request)).toEqual([]);

    await dayInput.fill('2026-11-27');
    await page.getByRole('button',{name:'Show day'}).click();
    await expect(page.getByRole('region',{name:'Day view'}).getByRole('heading',{name:'Assessment briefing'})).toHaveCount(2);
    const reads=[{method:'GET',from:'2026-11-27',to:'2026-11-27'}];
    expect(await calls(request)).toEqual(reads);
    const agendaDay=page.url();

    const assignedSchool='8554818c-eb0d-41af-8c34-e89ed704ac82';
    const assignedSchedule=new URLSearchParams({
      year:'2c4aff88-e3bb-4c7b-a0f3-6edcf7d4c73f',class:'a941b6f2-b08c-4f00-8cf7-ee0903108564',
      term:'49a2ba43-f560-472a-a6e3-87d6c9e1cb29',
    });
    await page.goto('/workspace/'+assignedSchool+'/timetable?'+assignedSchedule);
    await expect(page.getByRole('region',{name:'Weekly timetable periods'}).getByText('FIX · Fixture Teacher Subject')).toBeVisible();
    await expect(page.getByRole('link',{name:linkName,exact:true})).toHaveCount(0);
    expect((await page.goto(agendaDay.replace(school,assignedSchool)))?.status()).toBe(404);
    // The ordinary synthetic school grants academics.read; a copied selection still fails.
    const otherAcademicSchool='4b015a56-bceb-48ae-bdcd-536e529ee9e6';
    expect((await page.goto(agendaDay.replace(school,otherAcademicSchool)))?.status()).toBe(404);

    await page.goto(timetable+'?'+exactSchedule+'&view=print');
    await expect(page.getByRole('button',{name:'Print this class timetable',exact:true})).toBeVisible();
    await expect(page.getByRole('link',{name:linkName,exact:true})).toHaveCount(0);
    expect(await calls(request)).toEqual(reads);
    await set(request,{mode:'wrong-grant'});
    expect((await page.goto(agendaDay))?.status()).toBe(404);
    expect(await calls(request)).toEqual(reads);
  }finally{await set(request,{mode:'off',reset:true});}
});

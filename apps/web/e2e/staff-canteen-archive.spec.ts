import {expect,test} from '@playwright/test';
import {archiveCategory,archiveCookie,archiveCursor,archiveDate,archiveMenu,archiveSchool,archiveTrace} from './staff-canteen-archive-fixture.mjs';

const issuer='http://127.0.0.1:8024';
const category='/workspace/'+archiveSchool+'/staff-canteen/'+archiveCategory;
const record=category+'/'+archiveMenu;
const archive=record+'/archived-disposition';
const apiArchive='/categories/'+archiveCategory+'/menus/'+archiveMenu+'/archived-disposition';
const menuPage='?after='+archiveCursor;
const select=(day:string)=>'?day='+day+'&menuAfter='+archiveCursor;
type Read={method:string;path:string;query:string};

test('staff opens one withdrawn menu disposition from its later page and a changed date stays unverified',async({page,context,request})=>{
  const readTrace=async()=>{
    const r=await request.get(issuer+archiveTrace);
    expect(r.ok()).toBeTruthy();
    return await r.json() as Read[];
  };
  const before=await readTrace();
  const [name,value]=archiveCookie.split('=');
  await context.addCookies([{name,value,url:issuer}]);
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('link',{name:/Fixture Canteen Archive School/})).toBeVisible();
  await expect(page.getByRole('link',{name:/Orchard Learning School/})).toHaveCount(0);

  await page.goto(category);
  const next=page.getByRole('link',{name:'Next page',exact:true});
  await expect(next).toHaveAttribute('href',category+menuPage);
  await next.click();
  const menu=page.getByRole('link',{name:'Menu for '+archiveDate+' · Withdrawn',exact:true});
  await expect(menu).toHaveAttribute('href',record+'?menuAfter='+archiveCursor);
  await menu.click();
  const open=page.getByRole('link',{name:'Check recorded withdrawal disposition',exact:true});
  await expect(open).toHaveAttribute('href',archive+select(archiveDate));
  expect((await readTrace()).slice(before.length).filter(call=>call.path===apiArchive)).toEqual([]);

  const snapshot=(await readTrace()).length;
  await open.click();
  await expect(page.getByRole('region',{name:'Withdrawal disposition'}).getByText('Published, then withdrawn',{exact:true})).toBeVisible();
  await expect(page.getByText('Fictional private menu content',{exact:true})).toHaveCount(0);
  await expect(page.getByRole('link',{name:'Back to this meal category'})).toHaveAttribute('href',category+menuPage);
  expect((await readTrace()).slice(snapshot)).toEqual([
    {method:'GET',path:'/capabilities',query:''},{method:'GET',path:apiArchive,query:'?day='+archiveDate},
  ]);

  const changed='2091-04-07',negative=(await readTrace()).length;
  await page.goto(archive+select(changed));
  await expect(page.getByRole('region',{name:'Withdrawal disposition'}).getByRole('status')).toHaveText('The withdrawal disposition for this menu could not be verified.');
  await expect(page.getByText('Published, then withdrawn',{exact:true})).toHaveCount(0);
  await expect(page.getByRole('link',{name:'Retry this exact menu and date'})).toHaveAttribute('href',archive+select(changed));
  expect((await readTrace()).slice(negative)).toEqual([
    {method:'GET',path:'/capabilities',query:''},{method:'GET',path:apiArchive,query:'?day='+changed},
  ]);
  await page.getByRole('link',{name:'Back to this meal category'}).click();
  await expect(page).toHaveURL(category+menuPage);
  await expect(menu).toBeVisible();
  expect((await readTrace()).slice(before.length).every(call=>call.method==='GET')).toBeTruthy();
});

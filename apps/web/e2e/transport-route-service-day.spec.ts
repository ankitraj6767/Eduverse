import {expect,test,type BrowserContext,type Page} from '@playwright/test';

const routeReader='/workspace/2714133b-fc5a-4ac3-8e29-223f3c6b52a2/transport-routes/b48222cb-51d7-4c0e-8493-3e4212a7f692';
const tripOperator='/workspace/194d637c-635e-4bb7-9a08-7e03098e1787/transport-routes/22039868-0949-464c-a87d-974d718e97b6';

test('independent current permission is needed for both halves of the published route handoff',async({page})=>{
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
  await page.goto(routeReader);
  await expect(page.getByRole('heading',{name:'Exact route plan'})).toBeVisible();
  await expect(page.getByRole('link',{name:'Check this route’s school-day trips'})).toHaveCount(0);
  expect((await page.goto(routeReader+'/service-day'))?.status()).toBe(404);
  expect((await page.goto(tripOperator+'/service-day?assignedOnly=true'))?.status()).toBe(404);
});

const api='http://127.0.0.1:8024';
const health=api+'/health/transport-route-service-day';
const exactRoute='11c59e30-74b4-4c47-8eb2-049ef8a59cd0';
const routeAPI='/routes/'+exactRoute;
const routeView='/workspace/932d9be1-a825-492b-a583-3c25cd620b8b/transport-routes/'+exactRoute;
const query='?assignedOnly=true';
const serviceDay=routeView+'/service-day'+query;
type Traced={actor:string;method:string;operation:string;query:string};

async function optIn(context:BrowserContext,page:Page,actor:'joint'|'route-only'){
  await context.addCookies([{name:'fixture-transport-service-day',value:actor,url:api}]);
  await page.goto('/workspace');
  await page.getByRole('button',{name:'Continue to school sign-in'}).click();
  await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
  await expect(page.getByText('Fixture Route Service Day School',{exact:true})).toBeVisible();
}

test('joint route and trip reader verifies a single exact school service day without dispatch or roster writes',async({context,page,request})=>{
  await optIn(context,page,'joint');
  await page.goto(routeView+query);
  await expect(page.getByRole('heading',{name:'Exact route plan'})).toBeVisible();
  const check=page.getByRole('link',{name:'Check this route’s school-day trips',exact:true});
  await expect(check).toHaveAttribute('href',serviceDay);
  const before=(await(await request.get(health)).json() as Traced[]).length;
  const [navigation]=await Promise.all([
    page.waitForResponse(res=>new URL(res.url()).pathname===routeView+'/service-day'),check.click(),
  ]);
  expect(navigation.headers()['cache-control']).toContain('no-store');
  const exact=page.getByRole('region',{name:'Fixture exact service-day route',exact:true});
  await expect(exact.getByText('2026-11-26',{exact:true})).toBeVisible();
  await expect(exact.getByText('Pacific/Auckland',{exact:false})).toBeVisible();
  await expect(exact.locator('dt')).toHaveText(['Pickup trip','Drop-off trip']);
  await expect(exact.locator('dd')).toHaveText(['Started','Cancelled']);
  await expect(exact.getByText('Ready',{exact:true})).toHaveCount(0);
  await expect(page.getByRole('button',{name:/Start|End|Cancel|Mark/i})).toHaveCount(0);
  await expect(page.getByRole('link',{name:'Back to exact route plan'})).toHaveAttribute('href',routeView+query);
  expect((await(await request.get(health)).json() as Traced[]).slice(before)).toEqual([
    {actor:'joint',method:'GET',operation:'/route-capabilities',query:'assignedOnly=true'},
    {actor:'joint',method:'GET',operation:routeAPI,query:'assignedOnly=true'},
    {actor:'joint',method:'GET',operation:'/trip-capabilities',query:''},
    {actor:'joint',method:'GET',operation:routeAPI+'/trips',query:'from=2026-11-26&to=2026-11-26&limit=3'},
    {actor:'joint',method:'GET',operation:routeAPI,query:'assignedOnly=true'},
  ]);
});

test('route-only actor may read the identical published route but the direct service-day link never reads trip authority',async({context,page,request})=>{
  await optIn(context,page,'route-only');
  await page.goto(routeView+query);
  await expect(page.getByRole('heading',{name:'Fixture exact service-day route',level:1})).toBeVisible();
  await expect(page.getByRole('link',{name:'Check this route’s school-day trips'})).toHaveCount(0);
  const before=(await(await request.get(health)).json() as Traced[]).length;
  expect((await page.goto(serviceDay))?.status()).toBe(404);
  expect((await(await request.get(health)).json() as Traced[]).slice(before)).toEqual([
    {actor:'route-only',method:'GET',operation:'/route-capabilities',query:'assignedOnly=true'},
  ]);
});

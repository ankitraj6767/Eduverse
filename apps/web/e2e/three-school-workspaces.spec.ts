import { expect as standardExpect, test } from '@playwright/test';

const expect = standardExpect.configure({timeout:20_000});
const schools = [
  {key:'river',id:'2ab825f0-159f-4000-8000-000000000001',name:'River Example School',
    child:'Synthetic River Learner',accent:'#245EA8',tools:[true,false,true]},
  {key:'sky',id:'2ab825f0-159f-4000-8000-000000000002',name:'Sky Example School',
    child:'Synthetic Sky Learner',accent:'#613879',tools:[false,true,true]},
  {key:'grove',id:'2ab825f0-159f-4000-8000-000000000003',name:'Grove Example Preschool',
    child:'Synthetic Grove Learner',accent:'#2B674A',tools:[false,false,false]},
];
const modules = [
  ['My transport stop','my-transport'], ['My boarding bed','my-hostel'], ['Exam calendar','my-exams'],
];

for (const school of schools) {
  test('one build keeps the '+school.key+' guardian workspace scoped to its own profile', async ({page,context}) => {
    test.setTimeout(120_000);
    const base = '/workspace/'+school.id;
    await context.addCookies([{name:'fixture-tenant-profile',value:school.key,domain:'127.0.0.1',path:'/authorize'}]);
    await page.goto('/workspace');
    await page.getByRole('button',{name:'Continue to school sign-in'}).click();
    await expect(page.getByRole('heading',{name:'Choose a school'})).toBeVisible();
    const peers = schools.filter(peer=>peer.id!==school.id);
    const own = page.getByRole('link',{name:new RegExp(school.name)});
    await expect(own).toHaveAttribute('href',base);
    for (const peer of peers) await expect(page.getByRole('link',{name:new RegExp(peer.name)})).toHaveCount(0);
    await own.click();
    await expect(page).toHaveURL(base);
    const main = page.getByRole('main');
    await expect(main.getByRole('heading',{name:'School workspace',exact:true})).toBeVisible();
    await expect(main.locator('[data-workspace-accent] circle')).toHaveAttribute('fill',school.accent);
    const tools = main.getByRole('navigation',{name:'Workspace tools'});
    for (const [i,[label,route]] of modules.entries()) {
      const link = tools.getByRole('link',{name:label,exact:true});
      if (school.tools[i]) await expect(link).toHaveAttribute('href',base+'/'+route);
      else await expect(link).toHaveCount(0);
    }
    await tools.getByRole('link',{name:'My children',exact:true}).click();
    await expect(page).toHaveURL(base+'/my-children');
    const children = main.getByRole('region',{name:'Linked students'});
    await expect(children.getByText(school.child,{exact:true})).toBeVisible();
    for (const peer of peers) {
      await expect(children.getByText(peer.child,{exact:true})).toHaveCount(0);
    }
    for (const peer of peers) {
      const foreign = await page.goto('/workspace/'+peer.id+'/my-children');
      expect(foreign?.status()).toBe(404);
      await expect(main.getByText(peer.child,{exact:true})).toHaveCount(0);
      await expect(main.locator('[data-workspace-accent]')).toHaveCount(0);
    }
  });
}

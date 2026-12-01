import { expect, test } from '@playwright/test';

const cedar = 'ab100000-0000-4000-8000-000000000001';
const applicantName = 'Synthetic Public Applicant';

test('verified applicant submits a configured private application without school membership', async ({ page, browser, baseURL }) => {
  const password=process.env.EDUVERSE_SMOKE_INVITE_PASSWORD;
  test.skip(!password || process.env.EDUVERSE_SMOKE_ACADEMICS!=='1','Optional synthetic applicant fixture not enabled');
  // Three independent Keycloak sign-ins share this case; observation timeouts stay unchanged.
  test.setTimeout(75_000);
  await page.goto('/schools/cedar-school');
  await page.getByRole('link',{name:'Grade 5 synthetic applications'}).click();
  await expect(page.getByRole('heading',{name:'Grade 5 synthetic applications'})).toBeVisible();
  const exactForm = new URL(page.url()).pathname;
  await expect(page.getByLabel('Applicant name',{exact:true})).toHaveCount(0);
  await page.getByRole('button',{name:'Sign in to apply'}).click();
  await page.locator('#username').fill('synthetic-new-member');
  await page.locator('#password').fill(password!);
  await page.locator('#kc-login').click();
  const name=page.getByLabel('Applicant name',{exact:true});
  await expect(name).toBeEnabled();
  await name.fill(applicantName);
  await page.getByLabel('Preferred program (required)',{exact:true}).selectOption('Day');
  await page.getByRole('checkbox',{name:/reviewed these details/}).check();
  await page.getByRole('button',{name:'Submit application'}).click();
  await expect(page.getByRole('heading',{name:'Application status'})).toBeVisible();
  const ref=page.getByText(/^APP-[0-9A-F]{32}$/);
  await expect(ref).toBeVisible();
  const reference=await ref.textContent();
  if (!reference || !/^APP-[0-9A-F]{32}$/.test(reference)) throw new Error('Expected the exact applicant receipt.');
  const refreshed=await page.reload();
  expect(refreshed?.headers()['cache-control']).toContain('no-store');
  await expect(page.getByText(reference,{exact:true})).toBeVisible();
  const receipt=page.getByRole('region',{name:'Application status',exact:true});
  await expect(receipt.getByText('Under review',{exact:true})).toBeVisible();
  const submitted=await receipt.locator('time').getAttribute('datetime');
  if (!submitted || !Number.isFinite(Date.parse(submitted))) throw new Error('Expected the original submission time.');
  const returned = await browser.newContext({ baseURL });
  try {
    // A new context has neither the first browser session nor its Keycloak cookies.
    const returning = await returned.newPage();
    await returning.goto(exactForm);
    await expect(returning.getByRole('heading',{name:'Application status',exact:true})).toHaveCount(0);
    const returnedRef=returning.getByText(/^APP-[0-9A-F]{32}$/);
    await expect(returnedRef).toHaveCount(0);
    await returning.getByRole('button',{name:'Sign in to apply',exact:true}).click();
    await returning.locator('#username').fill('synthetic-new-member');
    await returning.locator('#password').fill(password!);
    await returning.locator('#kc-login').click();
    await expect(returning.getByRole('heading',{name:'Application status',exact:true})).toBeVisible();
    expect(new URL(returning.url()).pathname).toBe(exactForm);
    await expect(returnedRef).toBeVisible();
    expect((await returnedRef.textContent()) === reference).toBe(true);
    await expect(returning.getByRole('button',{name:'Submit application',exact:true})).toHaveCount(0);
    await expect(returning.getByLabel('Applicant name',{exact:true})).toHaveCount(0);
  } finally { await returned.close(); }
  expect((await page.goto('/workspace/'+cedar))?.status()).toBe(404);

  const registrarPassword=process.env.EDUVERSE_SMOKE_PASSWORD;
  if (!registrarPassword) throw new Error('Missing EDUVERSE_SMOKE_PASSWORD for the synthetic local registrar');
  const registrar=await browser.newContext({ baseURL });
  try {
    const staff=await registrar.newPage();
    await staff.goto('/workspace');
    await staff.getByRole('button',{name:'Continue to school sign-in',exact:true}).click();
    await staff.locator('#username').fill('synthetic-registrar');
    await staff.locator('#password').fill(registrarPassword);
    await staff.locator('#kc-login').click();
    await expect(staff.getByRole('heading',{name:'Choose a school',exact:true})).toBeVisible({timeout:15_000});

    const queue='/workspace/'+cedar+'/admissions';
    expect((await staff.goto(queue))?.status()).toBe(200);
    const cases=staff.getByRole('region',{name:'Admission cases',exact:true});
    // Normal Live seeds a fresh small queue. Require a complete page rather
    // than treating a match on a potentially partial page as unique.
    await expect(cases.getByRole('link',{name:'Next case page',exact:true})).toHaveCount(0);
    const exactCase=cases.getByRole('link',{name:reference,exact:true});
    await expect(exactCase).toHaveCount(1);
    const caseHref=await exactCase.getAttribute('href');
    const id=caseHref?.slice(queue.length+1)??'';
    expect(caseHref===queue+'/'+id&&
      /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/.test(id)).toBe(true);
    await exactCase.click();
    await expect(staff.getByRole('heading',{name:applicantName,level:1,exact:true})).toBeVisible();
    expect(new URL(staff.url()).pathname===caseHref).toBe(true);
    await expect(staff.getByText('Case '+reference,{exact:true})).toBeVisible();
    const currentStage=staff.getByRole('region',{name:'Current stage',exact:true});
    await expect(currentStage.getByText('Inquiry · In progress',{exact:true})).toBeVisible();
    const answers=staff.getByRole('region',{name:'Application form answers',exact:true});
    const program=answers.locator('dl > div').filter({
      has:staff.locator('dt').filter({hasText:/^Preferred program$/}),
    });
    await expect(program).toHaveCount(1);
    await expect(program.locator('dd')).toHaveText('Day');

    // Verify the existing next step for this exact case without selecting or moving it.
    const move=staff.getByRole('form',{name:'Move case',exact:true});
    await expect(move.locator('input[type="hidden"][name="revision"]')).toHaveValue('0');
    const nextStage=move.getByRole('combobox',{name:'Next stage',exact:true});
    await expect(nextStage).toBeEnabled();
    await expect(nextStage).toHaveValue('');
    await expect(nextStage.locator('option')).toHaveText(['Choose a permitted stage','Family meeting']);
    await expect(nextStage.locator('option[value="review"]')).toHaveText('Family meeting');
    await expect(staff.getByRole('form',{name:'Enroll student',exact:true})).toHaveCount(0);

    const history=staff.getByRole('region',{name:'Stage history',exact:true}).locator('ol > li strong');
    await expect(history).toHaveText(['Started at Inquiry']);
    if (!baseURL || !['http://localhost:3000','http://127.0.0.1:3000'].includes(baseURL) ||
      new URL(staff.url()).origin !== baseURL) throw new Error('Expected the disposable local admissions workspace.');
    // Move only to the configured nonfinal stage. This does not prove a meeting or document review.
    await nextStage.selectOption('review');
    await move.getByRole('button',{name:'Move case',exact:true}).click();
    const expectedHistory=['Started at Inquiry','Inquiry → Family meeting'];
    await expect(history).toHaveText(expectedHistory);

    // Confirm the exact committed case using a fresh page read, not the action's message.
    expect((await staff.reload())?.status()).toBe(200);
    expect(new URL(staff.url()).pathname===caseHref).toBe(true);
    await expect(staff.getByText('Case '+reference,{exact:true})).toBeVisible();
    await expect(currentStage.getByText('Family meeting · In progress',{exact:true})).toBeVisible();
    await expect(history).toHaveText(expectedHistory);
    await expect(move.locator('input[type="hidden"][name="revision"]')).toHaveValue('1');
    await expect(program.locator('dd')).toHaveText('Day');
    await expect(staff.getByRole('form',{name:'Enroll student',exact:true})).toHaveCount(0);
  } finally { await registrar.close(); }

  // The original applicant (not the staff context) reads the same form again.
  // Both nonfinal stages are OPEN. Only the public outcome and original receipt belong here.
  const postMove=await page.goto(exactForm);
  expect(postMove?.status()).toBe(200);
  expect(postMove?.headers()['cache-control']).toContain('no-store');
  expect(new URL(page.url()).pathname===exactForm).toBe(true);
  await expect(receipt.getByText('Under review',{exact:true})).toBeVisible();
  const postMoveRef=receipt.getByText(/^APP-[0-9A-F]{32}$/);
  await expect(postMoveRef).toBeVisible();
  expect((await postMoveRef.textContent())===reference).toBe(true);
  expect((await receipt.locator('time').getAttribute('datetime'))===submitted).toBe(true);
  for (const heading of ['Current stage','Stage history','Application form answers'])
    await expect(page.getByRole('heading',{name:heading,exact:true})).toHaveCount(0);
  const applicantMain=page.getByRole('main');
  for (const text of ['Inquiry','Family meeting','Family meeting · In progress','Inquiry → Family meeting',applicantName,'Preferred program'])
    await expect(applicantMain.getByText(text,{exact:true})).toHaveCount(0);
  await expect(page.getByRole('button',{name:'Submit application',exact:true})).toHaveCount(0);
  await expect(page.getByLabel('Applicant name',{exact:true})).toHaveCount(0);
});

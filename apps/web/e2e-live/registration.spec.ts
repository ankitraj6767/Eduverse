import { expect, test, type Page } from '@playwright/test';

const cedar = 'ab100000-0000-4000-8000-000000000001';
const willow = 'ab100000-0000-4000-8000-000000000002';

async function saveModuleBoundary(page: Page,label: string,enabled: 'true'|'false') {
  const region=page.getByRole('region',{name:label,exact:true});
  const choice=region.getByLabel(label+' status',{exact:true});
  const save=region.getByRole('button',{name:'Save '+label.toLowerCase()+' settings',exact:true});
  const revision=region.locator('input[type=hidden][name=revision]');
  await expect(choice).toBeEnabled();
  const before=await revision.inputValue();
  expect(before).toMatch(/^(?:0|[1-9][0-9]{0,15})$/);
  const next=Number(before)+1;
  expect(Number.isSafeInteger(next)).toBe(true);
  await choice.selectOption(enabled);
  await save.click();
  // A previous success and the user's choice can already be visible before
  // this save completes. Wait for the exact compare-and-set receipt first.
  await expect(revision).toHaveValue(String(next));
  await expect(region.getByRole('status').filter({hasText:/^Module settings saved\.$/})).toBeVisible();
  await expect(choice).toHaveValue(enabled);
  await expect(save).toBeEnabled();
}

test('a synthetic registrar signs in through Keycloak and creates a tenant-scoped student', async ({ page, context, browser }) => {
  test.setTimeout(120_000);
  const password = process.env.EDUVERSE_SMOKE_PASSWORD;
  if (!password) throw new Error('Missing EDUVERSE_SMOKE_PASSWORD for the synthetic local registrar');
  await test.step('diag:public-schools', async () => {
    const cedarPage = await page.goto('/schools/cedar-school');
    await expect(page.getByRole('heading', { name: 'Cedar School' })).toBeVisible();
    const withAcademicFixtures = process.env.EDUVERSE_SMOKE_ACADEMICS === '1';
    const gradeFive = page.getByRole('link', { name: 'Grade 5 synthetic applications', exact: true });
    const cedarFormHref = '/schools/cedar-school/apply/grade-five';
    if (withAcademicFixtures) {
      expect(cedarPage?.status()).toBe(200);
      await expect(gradeFive).toBeVisible();
      await expect(gradeFive).toHaveAttribute('href', cedarFormHref);
    }

    if (withAcademicFixtures) {
      const hindi = '/schools/hindi-demo-school';
      const variant = hindi + '?language=en';
      const brand = page.getByRole('heading', {name:'Synthetic Hindi School',exact:true});
      const hindiControl = page.getByRole('link', {name:'हिन्दी',exact:true});
      const englishControl = page.getByRole('link', {name:'English',exact:true});
      const root = page.locator('.page-shell');
      const canonical = page.locator('link[rel="canonical"]');
      expect((await page.goto(hindi))?.status()).toBe(200);
      await expect(brand).toBeVisible();
      await expect(root).toHaveAttribute('lang','hi');
      await expect(page.getByText('स्कूल का आधिकारिक पृष्ठ',{exact:true})).toBeVisible();
      await expect(hindiControl).toHaveAttribute('aria-current','true');
      await expect(englishControl).toHaveAttribute('lang','en');
      await expect(englishControl).toHaveAttribute('href',variant);
      // The standard live runner intentionally has no configured public origin.
      // With one configured (local differential rehearsal), neither variant is indexed separately.
      const hrefs = await canonical.evaluateAll(nodes=>nodes.map(node=>node.getAttribute('href')));
      expect(hrefs.length).toBeLessThanOrEqual(1);
      if (hrefs.length) expect(new URL(hrefs[0]!).pathname + new URL(hrefs[0]!).search).toBe(hindi);
      await englishControl.click();
      await expect(page).toHaveURL(variant);
      await expect(brand).toBeVisible();
      await expect(root).toHaveAttribute('lang','en');
      await expect(page.getByText('Official school page',{exact:true})).toBeVisible();
      await expect(englishControl).toHaveAttribute('aria-current','true');
      expect(await canonical.evaluateAll(nodes=>nodes.map(node=>node.getAttribute('href')))).toEqual(hrefs);
      await expect(hindiControl).toHaveAttribute('lang','hi');
      await expect(hindiControl).toHaveAttribute('href',hindi);
      await hindiControl.click();
      await expect(page).toHaveURL(hindi);
      await expect(root).toHaveAttribute('lang','hi');
    }

    // Stay in the same anonymous page so Willow is checked after the other school pages.
    const willowPage = await page.goto('/schools/willow-school');
    await expect(page.getByRole('heading', { name: 'Willow School' })).toBeVisible();
    if (withAcademicFixtures) {
      expect(willowPage?.status()).toBe(200);
      await expect(page.locator('.page-shell')).toHaveAttribute('lang','en');
      await expect(page.getByRole('link',{name:'हिन्दी',exact:true})).toHaveCount(0);
      await expect(page.getByRole('link',{name:'English',exact:true})).toHaveCount(0);
      await expect(page.getByRole('heading',{name:'Synthetic Hindi School',exact:true})).toHaveCount(0);
      await expect(gradeFive).toHaveCount(0);
      await expect(page.locator('a[href="' + cedarFormHref + '"]')).toHaveCount(0);
      await expect(page.getByRole('link', { name: 'View open applications', exact: true })).toHaveCount(0);
      await expect(page.getByRole('list', { name: 'Open applications', exact: true })).toHaveCount(0);
      await expect(page.getByText(/^(Online applications are|School website content is) temporarily unavailable\.$/)).toHaveCount(0);
    }
    await page.getByRole('link', { name: 'Open school workspace' }).click();
  });
  await test.step('diag:school-sign-in', async () => {
    await page.getByRole('button', { name: 'Continue to school sign-in' }).click();
    await page.locator('#username').fill('synthetic-registrar');
    await page.locator('#password').fill(password);
    await page.locator('#kc-login').click();
    await expect(page.getByRole('heading', { name: 'Choose a school' })).toBeVisible({ timeout: 15_000 });
    expect((await context.cookies()).find((cookie) => cookie.name === 'eduverse-session')?.httpOnly).toBe(true);
  });
  await test.step('diag:signed-workspace', async () => {
    await expect(page.getByRole('link', { name: /Willow School/ })).toHaveCount(0);
    const denied = await page.goto('/workspace/' + willow);
    expect(denied?.status()).toBe(404);
    await page.goto('/workspace/' + cedar);
    await expect(page.getByRole('heading', { name: 'Student directory' })).toBeVisible();
  });
  const number = await test.step('diag:create-student', async () => {
    await page.getByText('Add student', { exact: true }).click();
    const number = 'SMOKE-' + crypto.randomUUID().slice(0, 8);
    await page.getByLabel('Student number').fill(number);
    await page.getByLabel('Display name').fill('Synthetic Smoke Learner');
    await page.getByRole('button', { name: 'Create student record' }).click();
    await expect(page.getByRole('status').filter({ hasText: 'Student record created' })).toBeVisible();
    await expect(page.getByRole('cell', { name: number })).toBeVisible();
    return number;
  });
  if (process.env.EDUVERSE_SMOKE_ACADEMICS === '1') {
    await test.step('diag:academic-placement', async () => {
      const student = page.getByRole('row').filter({hasText: number});
      await student.getByRole('link', {name: 'Synthetic Smoke Learner'}).click();
      const displayName = page.getByLabel('Student display name', {exact: true});
      await expect(displayName).toBeEnabled();
      await displayName.fill('Synthetic Renamed Learner');
      await page.getByRole('button', {name: 'Save display name'}).click();
      await expect(page.getByRole('status').filter({hasText: 'Display name saved'})).toBeVisible();
      await page.reload();
      await expect(page.getByRole('heading', {name: 'Synthetic Renamed Learner'})).toBeVisible();
      const year = 'Live QA ' + crypto.randomUUID().slice(0, 8);
      await page.goto('/workspace/' + cedar + '/academics');
      await page.getByLabel('Year name').fill(year);
      await page.getByLabel('Start date').fill('2025-01-01');
      await page.getByLabel('End date').fill('2025-12-31');
      await page.getByRole('button', {name: 'Create year'}).click();
      await expect(page.getByRole('status').filter({hasText: 'Academic year created'})).toBeVisible();
      await page.getByRole('link', {name: 'View classes for ' + year}).click();
      await page.getByLabel('Class name').fill('Synthetic Cohort');
      await page.getByLabel('Section', {exact: true}).fill('A');
      await page.getByRole('button', {name: 'Create class'}).click();
      await expect(page.getByRole('status').filter({hasText: 'Class created'})).toBeVisible();
      await page.getByRole('link', {name: 'View roster for Synthetic Cohort section A'}).click();
      await page.getByLabel('Student', {exact: true}).selectOption({label: number + ' · Synthetic Renamed Learner'});
      await page.getByRole('button', {name: 'Confirm placement'}).click();
      await expect(page.getByRole('status').filter({hasText: 'Student placed in this class'})).toBeVisible();
      await page.reload();
      await expect(page.getByRole('cell', {name: number})).toBeVisible();
    });
    const attendanceUrl = await test.step('diag:attendance', async () => {
      await page.getByRole('link', {name: 'Class attendance'}).click();
      await page.getByLabel('Attendance date', {exact: true}).fill('2025-02-12');
      await page.getByRole('button', {name: 'View attendance'}).click();
      await expect(page.getByText('Not marked', {exact: true})).toBeVisible();
      await page.getByLabel('Attendance status for Synthetic Renamed Learner (' + number + ')').selectOption('PRESENT');
      await page.getByRole('button', {name: 'Save mark'}).click();
      await expect(page.getByRole('status').filter({hasText: 'Attendance saved'})).toBeVisible();
      await page.reload();
      await expect(page.locator('.attendance-status').filter({hasText: /^Present$/})).toBeVisible();
      const attendanceUrl = page.url();
      return attendanceUrl;
    });
    await test.step('diag:module-controls', async () => {
      const modulesUrl = '/workspace/' + cedar + '/modules';
      expect((await page.goto('/workspace/' + willow + '/modules'))?.status()).toBe(404);
      expect((await page.goto(modulesUrl))?.status()).toBe(200);
      await expect(page.getByRole('heading', {name:'Library Reservations',exact:true})).toBeVisible();
      const eventSettings = page.getByRole('region', {name:'Event Registration',exact:true});
      const seatIntake = eventSettings.getByLabel('Event Registration status', {exact:true});
      await expect(seatIntake).toHaveValue('false');
      await saveModuleBoundary(page,'Event Registration','true');
      await saveModuleBoundary(page,'Event Registration','false');
      await saveModuleBoundary(page,'Attendance','false');
      expect((await page.goto(attendanceUrl))?.status()).toBe(404);
      await page.goto(modulesUrl);
      await saveModuleBoundary(page,'Attendance','true');
      await page.goto(attendanceUrl);
      await expect(page.locator('.attendance-status').filter({hasText: /^Present$/})).toBeVisible();
    });
  }
  if (process.env.EDUVERSE_SMOKE_ACADEMICS === '1') {
    await test.step('diag:admissions', async () => {
      expect((await page.goto('/workspace/' + willow + '/admissions'))?.status()).toBe(404);
      await page.goto('/workspace/' + cedar + '/admissions');
      const caseRef = 'LIVE-CASE-' + crypto.randomUUID().slice(0, 8);
      await page.getByLabel('Applicant name', {exact: true}).fill('Synthetic Admission Applicant');
      await page.getByLabel('Case reference', {exact: true}).fill(caseRef);
      await page.getByLabel('Admission pipeline', {exact: true}).selectOption({label: 'Synthetic admissions pipeline'});
      await page.getByRole('button', {name: 'Create admission case'}).click();
      await expect(page.getByRole('heading', {name: 'Synthetic Admission Applicant'})).toBeVisible();
    });
    await test.step('diag:admission-review', async () => {
      await page.getByLabel('Next stage', {exact: true}).selectOption('review');
      await page.getByRole('button', {name: 'Move case', exact: true}).click();
      await expect(page.getByText('Inquiry → Family meeting', {exact: true})).toBeVisible();
    });
    await test.step('diag:admission-accept', async () => {
      await page.getByLabel('Next stage', {exact: true}).selectOption('accepted');
      await page.getByRole('button', {name: 'Move case', exact: true}).click();
      await expect(page.getByText('Family meeting → Offer approved', {exact: true})).toBeVisible();
    });
    const {newNumber, caseUrl} = await test.step('diag:admission-enrollment-submit', async () => {
      const newNumber = 'LIVE-ADMIT-' + crypto.randomUUID().slice(0, 8);
      await page.getByLabel('New student number', {exact: true}).fill(newNumber);
      const caseUrl=page.url();
      const [response]=await Promise.all([
        page.waitForResponse(reply=>reply.url()===caseUrl&&reply.request().method()==='POST'),
        page.getByRole('button', {name: 'Enroll student', exact: true}).click(),
      ]);
      expect(response.ok()).toBe(true);
      expect(await response.finished()).toBeNull();
      return {newNumber,caseUrl};
    });
    await test.step('diag:admission-enrollment-confirmation', async () => {
      // Require visible confirmation or a precise read-only recovery affordance
      // before the durable GET. An HTTP action response alone is not confirmation.
      const student=page.getByRole('link',{name:newNumber,exact:true});
      const recorded=page.getByRole('status').filter({hasText:/^An enrollment is recorded for this case and student number\.$/});
      const check=page.getByRole('link',{name:'Check recorded enrollment',exact:true})
        .or(page.getByRole('link',{name:'Check enrollment status',exact:true}))
        .or(page.getByRole('button',{name:'Check enrolled student',exact:true}));
      await expect(student.or(recorded).or(check).filter({visible:true}).first()).toBeVisible();
    });
    await test.step('diag:admission-enrollment-readback', async () => {
      // A fresh read is the durable evidence, never an automatic second enrollment.
      expect((await page.reload())?.status()).toBe(200);
      expect(page.url()===caseUrl).toBe(true);
      await expect(page.getByRole('link',{name:newNumber,exact:true})).toHaveCount(1);
      await expect(page.getByRole('form',{name:'Enroll student',exact:true})).toHaveCount(0);
    });
    await test.step('diag:admission-enrollment-learner-navigation', async () => {
      await page.getByRole('link', {name: newNumber, exact: true}).click();
      await expect(page.getByRole('heading', {name: 'Synthetic Admission Applicant'})).toBeVisible();
    });
  }
  if (process.env.EDUVERSE_SMOKE_ACADEMICS === '1') {
    await test.step('assigned class group activities', async () => {
      const activityYear = 'ac240000-0000-4000-8000-000000000001';
      const assigned = 'ac240000-0000-4000-8000-000000000002';
      const sibling = 'ac240000-0000-4000-8000-000000000003';
      const classPath = '/workspace/' + cedar + '/my-classes';
      const query = (classId: string) => '?year=' + activityYear + '&class=' + classId;
      const day = '2024-05-06';
      const neighbor = '2024-05-07';
      const empty = 'No group activity categories are recorded for this date.';
      // Reuse the genuine signed session in memory, but force native form submission.
      const coldContext = await browser.newContext({
        baseURL: 'http://localhost:3000',
        storageState: await context.storageState(),
        javaScriptEnabled: false,
      });
      try {
        const coldPage = await coldContext.newPage();
        await coldPage.goto(classPath + query(assigned));
        await coldPage.getByRole('link', {name: 'Class activity log', exact: true}).click();
        const picker = classPath + '/activity-log' + query(assigned);
        await expect(coldPage.locator('meta[name="referrer"]')).toHaveAttribute('content', 'same-origin');
        await expect(coldPage).toHaveURL(picker);
        await expect(coldPage.getByText(empty, {exact: true})).toHaveCount(0);
        await coldPage.getByLabel('School activity date', {exact: true}).fill(day);
        await coldPage.getByRole('button', {name: 'View activity log', exact: true}).click();
        await expect(coldPage).toHaveURL(picker + '&date=' + day);
        await expect(coldPage.getByText(empty, {exact: true})).toBeVisible();
        await expect(coldPage.getByText('School timezone: Asia/Kolkata', {exact: true})).toBeVisible();
        await coldPage.getByRole('link', {name: 'Review Art', exact: true}).click();
        await expect(coldPage.getByText(/Record Art for Synthetic activity class/)).toBeVisible();
        await expect(coldPage.getByText(empty, {exact: true})).toBeVisible();
        await coldPage.getByRole('button', {name: 'Confirm group activity', exact: true}).click();
        await expect(coldPage.getByRole('status').filter({hasText: 'Art is recorded for this date.'})).toBeVisible();
        // A fresh navigation without the confirmation query must read the persisted row.
        const recorded = coldPage.getByRole('list', {name: 'Recorded group activities'});
        const readback = await coldPage.goto(picker + '&date=' + day);
        expect(readback?.headers()['cache-control']).toContain('no-store');
        await expect(recorded.getByRole('listitem')).toHaveText(['Art']);
        await coldPage.goto(picker + '&date=' + neighbor);
        await expect(coldPage.getByText(empty, {exact: true})).toBeVisible();
        await expect(recorded).toHaveCount(0);
        const unassigned = await coldPage.goto(classPath + '/activity-log' + query(sibling) + '&date=' + day);
        expect(unassigned?.status()).toBe(404);
        await expect(recorded).toHaveCount(0);
        await expect(coldPage.getByRole('button', {name: 'Confirm group activity', exact: true})).toHaveCount(0);
      } finally {
        await coldContext.close();
      }
    });
  }
  const invitePassword = process.env.EDUVERSE_SMOKE_INVITE_PASSWORD;
  if (invitePassword) {
    await test.step('diag:invitations', async () => {
      const deniedInvite = await page.goto('/workspace/' + willow + '/invitations');
      expect(deniedInvite?.status()).toBe(404);
      await page.goto('/workspace/' + cedar + '/invitations');
      await page.getByLabel('Verified email address').fill('new-member@example.test');
      await page.getByRole('button', {name: 'Create invitation'}).click();
      await expect(page.getByRole('status').filter({hasText: 'Invitation created'})).toBeVisible();
      const token = await page.getByLabel('Invitation code').inputValue();
      expect(token).toMatch(/^[A-Za-z0-9_-]{43}$/);
      const inviteId = await page.getByRole('region', {name: 'Invitation details'}).getByLabel('Invitation ID', {exact: true}).inputValue();
      const memberContext = await browser.newContext({baseURL: 'http://localhost:3000'});
      try {
        const member = await memberContext.newPage();
        await member.goto('/join-school');
        await member.getByRole('button', {name: 'Sign in to use an invitation'}).click();
        await member.locator('#username').fill('synthetic-new-member');
        await member.locator('#password').fill(invitePassword);
        await member.locator('#kc-login').click();
        await expect(member.getByRole('heading', {name: 'Join a school'})).toBeVisible();
        await member.getByLabel('School ID').fill(cedar);
        await member.getByLabel('Invitation code').fill(token);
        await member.getByRole('button', {name: 'Join school'}).click();
        await expect(member.getByRole('link', {name: /Cedar School/})).toBeVisible();
        await expect(member.getByRole('link', {name: /Willow School/})).toHaveCount(0);
        expect((await member.goto('/workspace/' + cedar + '/invitations'))?.status()).toBe(404);
        await member.goto('/join-school');
        await member.getByLabel('School ID').fill(cedar);
        await member.getByLabel('Invitation code').fill(token);
        await member.getByRole('button', {name: 'Join school'}).click();
        await expect(member.getByRole('alert').filter({hasText: 'invitation can’t be used'})).toBeVisible();
      } finally {
        await memberContext.close();
      }
      const revokeForm = page.getByRole('form', {name: 'Revoke an invitation'});
      await revokeForm.getByLabel('Invitation ID').fill(inviteId);
      await revokeForm.getByLabel('Confirm revoking this exact pending invitation', {exact: true}).check();
      await revokeForm.getByRole('button', {name: 'Revoke invitation', exact: true}).click();
      await expect(revokeForm.getByRole('alert')).toHaveText('This invitation is not currently pending in this school.');
    });
  }
});

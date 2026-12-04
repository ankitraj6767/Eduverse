import { expect, test, type Locator, type Request } from '@playwright/test';

const cedar = 'ab100000-0000-4000-8000-000000000001';
const applicantName = 'Synthetic Public Applicant';
const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/;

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
  await expect(page.getByRole('heading',{name:'Application status',exact:true})).toHaveCount(0);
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

  // Only the public outcome and original receipt belong to the applicant session.
  async function assertApplicantOutcome(outcome:'Under review'|'Approved') {
    const visit=await page.goto(exactForm);
    expect(visit?.status()).toBe(200);
    expect(visit?.headers()['cache-control']).toContain('no-store');
    expect(new URL(page.url()).pathname===exactForm).toBe(true);
    await expect(receipt.getByText(outcome,{exact:true})).toBeVisible();
    const ownRef=receipt.getByText(/^APP-[0-9A-F]{32}$/);
    await expect(ownRef).toBeVisible();
    expect((await ownRef.textContent())===reference).toBe(true);
    expect((await receipt.locator('time').getAttribute('datetime'))===submitted).toBe(true);
    for (const heading of ['Current stage','Stage history','Application form answers','Enroll student','Class roster'])
      await expect(page.getByRole('heading',{name:heading,exact:true})).toHaveCount(0);
    const applicantMain=page.getByRole('main');
    for (const text of ['Inquiry','Family meeting','Family meeting · In progress','Inquiry → Family meeting',
      'Offer approved','Family meeting → Offer approved',applicantName,'Preferred program'])
      await expect(applicantMain.getByText(text,{exact:true})).toHaveCount(0);
    await expect(page.getByRole('button',{name:'Submit application',exact:true})).toHaveCount(0);
    await expect(page.getByLabel('Applicant name',{exact:true})).toHaveCount(0);
  }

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
      uuid.test(id)).toBe(true);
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

    await assertApplicantOutcome('Under review');
    // An action may replace its own form after revalidation. Wait for the single
    // app response, then use a fresh read for the evidence instead of a transient status.
    async function completeCaseOrPlacementAction(click:()=>Promise<void>) {
      const target=staff.url();
      const [response]=await Promise.all([
        staff.waitForResponse((reply)=>reply.url()===target&&reply.request().method()==='POST'),click(),
      ]);
      expect(response.ok()).toBe(true);
      expect(await response.finished()).toBeNull();
    }
    // The configured canonical fixture grants this test registrar the exact final-decision
    // permission. No attachment, officer review or notification is assumed or simulated.
    const approval='Offer approved (final decision: Approved)';
    await expect(nextStage.locator('option')).toHaveText(['Choose a permitted stage',approval]);
    await expect(nextStage.locator('option[value="accepted"]')).toHaveText(approval);
    await nextStage.selectOption('accepted');
    await completeCaseOrPlacementAction(()=>move.getByRole('button',{name:'Move case',exact:true}).click());
    const approvedHistory=[...expectedHistory,'Family meeting → Offer approved'];
    expect((await staff.reload())?.status()).toBe(200);
    expect(new URL(staff.url()).pathname===caseHref).toBe(true);
    await expect(staff.getByText('Case '+reference,{exact:true})).toBeVisible();
    await expect(currentStage.getByText('Offer approved · Approved',{exact:true})).toBeVisible();
    await expect(history).toHaveText(approvedHistory);
    await assertApplicantOutcome('Approved');

    const enrollment=staff.getByRole('form',{name:'Enroll student',exact:true});
    await expect(enrollment.locator('input[type="hidden"][name="revision"]')).toHaveValue('2');
    await expect(staff.getByRole('link',{name:'Continue to class placement',exact:true})).toHaveCount(0);
    const suffix=crypto.randomUUID().slice(0,8);
    const studentNumber='LIVE-APP-'+suffix;
    await enrollment.getByLabel('New student number',{exact:true}).fill(studentNumber);
    await completeCaseOrPlacementAction(()=>enrollment.getByRole('button',{name:'Enroll student',exact:true}).click());
    expect((await staff.reload())?.status()).toBe(200);
    const studentLink=staff.getByRole('link',{name:studentNumber,exact:true});
    await expect(studentLink).toHaveCount(1);
    const exactStudent=new URL((await studentLink.getAttribute('href'))!,baseURL);
    const students='/workspace/'+cedar+'/students/';
    const studentId=exactStudent.pathname.slice(students.length);
    expect(exactStudent.origin===baseURL&&exactStudent.pathname===students+studentId&&uuid.test(studentId)).toBe(true);
    await expect(staff.getByRole('form',{name:'Enroll student',exact:true})).toHaveCount(0);

    // Create a separate empty destination with the existing ordinary academic forms;
    // don't depend on the placement test in another file running first.
    const academics='/workspace/'+cedar+'/academics';
    async function academicLinkTarget(link:Locator) {
      const href=await link.getAttribute('href');
      if (!href) throw new Error('Expected an academic navigation link.');
      const target=new URL(href,baseURL);
      expect(target.origin===baseURL&&target.pathname===academics&&!target.hash&&
        !target.username&&!target.password).toBe(true);
      return target;
    }
    async function followAcademicLink(link:Locator,target:URL) {
      await link.click();
      // A Next Link can finish the click before committing its new URL.
      // Check only a boolean so a sealed placement URL is not echoed on failure.
      await expect.poll(()=>staff.url()===target.href).toBe(true);
    }

    const yearName='Live admission year '+suffix, className='Live admission class '+suffix;
    // Cedar's disposable school is in Asia/Kolkata. Pin the date and its year
    // together so crossing midnight or New Year during the journey cannot switch scope.
    const schoolDay=new Intl.DateTimeFormat('en-CA',{
      year:'numeric',month:'2-digit',day:'2-digit',timeZone:'Asia/Kolkata',
    }).format(new Date());
    expect(/^\d{4}-\d{2}-\d{2}$/.test(schoolDay)).toBe(true);
    const schoolYear=schoolDay.slice(0,4);
    expect((await staff.goto(academics))?.status()).toBe(200);
    const yearForm=staff.getByRole('form',{name:'New academic year',exact:true});
    await yearForm.getByLabel('Year name',{exact:true}).fill(yearName);
    await yearForm.getByLabel('Start date',{exact:true}).fill(schoolYear+'-01-01');
    await yearForm.getByLabel('End date',{exact:true}).fill(schoolYear+'-12-31');
    await yearForm.getByRole('button',{name:'Create year',exact:true}).click();
    await expect(yearForm.getByRole('status')).toHaveText('Academic year created.');
    const yearLink=staff.getByRole('link',{name:'View classes for '+yearName,exact:true});
    const yearTarget=await academicLinkTarget(yearLink);
    const yearId=yearTarget.searchParams.get('year')??'';
    expect(uuid.test(yearId)&&yearTarget.searchParams.size===1).toBe(true);
    await followAcademicLink(yearLink,yearTarget);
    const classForm=staff.getByRole('form',{name:'New class',exact:true});
    await classForm.getByLabel('Class name',{exact:true}).fill(className);
    await classForm.getByLabel('Section',{exact:true}).fill('A');
    await classForm.getByRole('button',{name:'Create class',exact:true}).click();
    await expect(classForm.getByRole('status')).toHaveText('Class created.');
    const destination=staff.getByRole('link',{name:'View roster for '+className+' section A',exact:true});
    await expect(destination).toBeVisible();
    const classTarget=await academicLinkTarget(destination);
    const classId=classTarget.searchParams.get('class')??'';
    expect(uuid.test(classId)&&classTarget.searchParams.get('year')===yearId&&classTarget.searchParams.size===2).toBe(true);

    // Return through the issued, session-bound exact admission link, not an arbitrary
    // directory selection or a new student. A fresh read must confirm the same case.
    expect((await staff.goto(caseHref!))?.status()).toBe(200);
    await expect(staff.getByText('Case '+reference,{exact:true})).toBeVisible();
    expect(new URL((await studentLink.getAttribute('href'))!,baseURL).pathname===exactStudent.pathname).toBe(true);
    const startPlacement=staff.getByRole('link',{name:'Continue to class placement',exact:true});
    const placementEntry=await academicLinkTarget(startPlacement);
    const placementToken=placementEntry.searchParams.get('placement');
    expect(!!placementToken&&placementEntry.searchParams.size===1).toBe(true);
    await followAcademicLink(startPlacement,placementEntry);
    const exactPlacementStudent=staff.getByRole('region',{name:'Exact placement student',exact:true});
    await expect(exactPlacementStudent).toContainText(applicantName+' ('+studentNumber+')');
    const placementYear=staff.getByRole('link',{name:'View classes for '+yearName,exact:true});
    const placementYearTarget=await academicLinkTarget(placementYear);
    expect(placementYearTarget.searchParams.get('year')===yearId&&placementYearTarget.searchParams.size===2&&
      placementYearTarget.searchParams.get('placement')===placementToken).toBe(true);
    await followAcademicLink(placementYear,placementYearTarget);
    const placementClass=staff.getByRole('link',{name:'Choose class for placement: '+className+' section A',exact:true});
    const placementClassTarget=await academicLinkTarget(placementClass);
    expect(placementClassTarget.searchParams.get('year')===yearId&&placementClassTarget.searchParams.get('class')===classId&&
      placementClassTarget.searchParams.get('placement')===placementToken&&placementClassTarget.searchParams.size===3).toBe(true);
    await followAcademicLink(placementClass,placementClassTarget);
    const selectedClassUrl=staff.url();
    const selected=new URL(selectedClassUrl);
    expect(selected.origin===baseURL&&selected.pathname===academics&&selected.searchParams.get('year')===yearId&&
      selected.searchParams.get('class')===classId&&selected.searchParams.get('placement')===placementToken).toBe(true);
    await expect(exactPlacementStudent).toContainText(applicantName+' ('+studentNumber+')');
    const roster=staff.getByRole('region',{name:'Class roster',exact:true});
    await expect(roster).toContainText('No students are listed on this page.');
    const placement=staff.getByRole('form',{name:'Place a student',exact:true});
    const candidate=placement.getByLabel('Student',{exact:true});
    await expect(candidate).toHaveValue(studentId);
    await expect(candidate.locator('option')).toHaveText(['Choose a student',studentNumber+' · '+applicantName]);

    let placementPosts=0;
    const observePlacement=(req:Request)=>{
      if(req.method()==='POST'&&req.url()===selectedClassUrl)placementPosts++;
    };
    staff.on('request',observePlacement);
    try {
      await completeCaseOrPlacementAction(()=>placement.getByRole('button',{name:'Confirm placement',exact:true}).click());
      expect((await staff.reload())?.status()).toBe(200);
      expect(staff.url()===selectedClassUrl).toBe(true);
      const recorded=staff.getByRole('region',{name:'Placement already recorded',exact:true});
      await expect(recorded).toContainText(className+' · Section A for '+yearName);
      const entry=roster.getByRole('row').filter({has:staff.getByRole('cell',{name:studentNumber,exact:true})});
      await expect(entry).toHaveCount(1);
      await expect(entry.getByRole('cell',{name:applicantName,exact:true})).toBeVisible();
      await expect(placement).toHaveCount(0);

      await test.step('diag:attendance-for-recorded-admission-placement',async()=>{
        const link=staff.getByRole('navigation',{name:'Class tools',exact:true})
          .getByRole('link',{name:'Class attendance',exact:true});
        await expect(link).toBeVisible();
        const href=await link.getAttribute('href');
        if (!href) throw new Error('Expected a class attendance navigation link.');
        const handoff=new URL(href,baseURL);
        const ticket=handoff.searchParams.get('fromPlacement');
        expect(handoff.origin===baseURL&&handoff.pathname==='/workspace/'+cedar+'/attendance'&&
          !handoff.hash&&!handoff.username&&!handoff.password&&handoff.searchParams.size===3&&
          handoff.searchParams.get('year')===yearId&&handoff.searchParams.get('class')===classId&&!!ticket).toBe(true);
        await link.click();
        // Observe the committed route, never print the sealed return ticket.
        await expect.poll(()=>staff.url()===handoff.href).toBe(true);
        const dateForm=staff.getByRole('form',{name:'Choose attendance date',exact:true});
        await expect(dateForm).toBeVisible();
        await dateForm.getByLabel('Attendance date',{exact:true}).fill(schoolDay);
        await dateForm.getByRole('button',{name:'View attendance',exact:true}).click();

        await expect.poll(()=>{
          const opened=new URL(staff.url());
          return opened.origin===baseURL&&opened.pathname===handoff.pathname&&!opened.hash&&
            !opened.username&&!opened.password&&opened.searchParams.size===4&&
            opened.searchParams.get('year')===yearId&&opened.searchParams.get('class')===classId&&
            opened.searchParams.get('date')===schoolDay&&opened.searchParams.get('fromPlacement')===ticket;
        }).toBe(true);
        const attendanceUrl=staff.url();
        const attendance=staff.getByRole('region',{name:'Attendance for '+schoolDay,exact:true});
        await expect(attendance).toBeVisible();
        await expect(attendance.getByRole('link',{name:'Jump to student from placement',exact:true}))
          .toHaveAttribute('href','#student-from-placement');
        const learner=attendance.locator('li#student-from-placement');
        await expect(learner.getByText(applicantName,{exact:true})).toBeVisible();
        await expect(learner.getByText('Student number: '+studentNumber,{exact:true})).toBeVisible();
        await expect(learner.getByText('Not marked',{exact:true})).toBeVisible();
        const learnerLabel=applicantName+' ('+studentNumber+')';
        const mark=learner.getByRole('form',{name:'Mark attendance for '+learnerLabel,exact:true});
        await expect(mark.locator('input[type="hidden"][name="expectedRevision"]')).toHaveValue('0');
        const status=mark.getByLabel('Attendance status for '+learnerLabel,{exact:true});
        await expect(status).toBeEnabled();
        await status.selectOption('PRESENT');

        let attendancePosts=0;
        const observeAttendance=(req:Request)=>{
          if(req.method()==='POST'&&req.url()===attendanceUrl)attendancePosts++;
        };
        staff.on('request',observeAttendance);
        try {
          // No retry. A transport response is not the persisted mark; the
          // separately loaded, still-scoped roster supplies that evidence.
          await completeCaseOrPlacementAction(()=>mark.getByRole('button',{name:'Save mark',exact:true}).click());
          expect((await staff.reload())?.status()).toBe(200);
          expect(staff.url()===attendanceUrl).toBe(true);
          await expect(learner.getByText('Student number: '+studentNumber,{exact:true})).toBeVisible();
          await expect(learner.locator('.attendance-status')).toHaveText('Present');
          expect(attendancePosts).toBe(1);
        } finally { staff.off('request',observeAttendance); }

        const back=staff.getByRole('navigation',{name:'Breadcrumb',exact:true})
          .getByRole('link',{name:className+' · A',exact:true});
        const returnedPlacement=await academicLinkTarget(back);
        expect(returnedPlacement.searchParams.size===3&&returnedPlacement.searchParams.get('year')===yearId&&
          returnedPlacement.searchParams.get('class')===classId&&returnedPlacement.searchParams.get('placement')===placementToken).toBe(true);
        await followAcademicLink(back,returnedPlacement);
        await expect(exactPlacementStudent).toContainText(learnerLabel);
        await expect(recorded).toContainText(className+' · Section A for '+yearName);
        await expect(entry).toHaveCount(1);
        await expect(entry.getByRole('cell',{name:applicantName,exact:true})).toBeVisible();
      });

      const originalCase=exactPlacementStudent.getByRole('link',{name:'Back to this admission case',exact:true});
      await expect(originalCase).toHaveAttribute('href',caseHref!);
      await originalCase.click();
      await expect(staff.getByText('Case '+reference,{exact:true})).toBeVisible();
      await expect(staff.getByRole('link',{name:studentNumber,exact:true})).toBeVisible();
      await expect(staff.getByRole('form',{name:'Enroll student',exact:true})).toHaveCount(0);
      expect(placementPosts).toBe(1);
    } finally { staff.off('request',observePlacement); }
  } finally { await registrar.close(); }

  await assertApplicantOutcome('Approved');
});

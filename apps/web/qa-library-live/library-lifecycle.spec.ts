import { readFile } from 'node:fs/promises';
import { expect, test, type Page } from '@playwright/test';

const api = 'http://127.0.0.1:8080/api/v1/schools/';
const base = 'http://localhost:3000';
const cedar = 'ab100000-0000-4000-8000-000000000001';
const willow = 'ab100000-0000-4000-8000-000000000002';
const learner = 'ab610000-0000-4000-8000-000000000001';
const unrelated = 'ab610000-0000-4000-8000-000000000002';
const otherLearner = 'ab610000-0000-4000-8000-000000000003';
const book = 'ab640000-0000-4000-8000-000000000001';
const copy = 'ab650000-0000-4000-8000-000000000001';
const otherBook = 'ab640000-0000-4000-8000-000000000003';
const otherCopy = 'ab650000-0000-4000-8000-000000000003';
const otherLoan = 'ab660000-0000-4000-8000-000000000003';
const title = 'Synthetic Rivers Guide';
const accession = 'QA-RIVER-ONE';
const history = '/workspace/' + cedar + '/my-library/loans';
type Actor = 'registrar' | 'reviewer' | 'publisher' | 'guardian' | 'student';

async function signIn(page: Page, username: string, password: string) {
  await page.goto('/workspace');
  await page.getByRole('button', {name: 'Continue to school sign-in'}).click();
  await page.locator('#username').fill(username);
  await page.locator('#password').fill(password);
  await page.locator('#kc-login').click();
  await expect(page.getByRole('heading', {name: 'Choose a school'})).toBeVisible({timeout: 15_000});
}
function password(key: string) {
  const value = process.env[key];
  if (!value) throw new Error('Missing synthetic login fixture: ' + key);
  return value;
}

test('authorized physical checkout and return are visible only in exact private learner histories', async ({browser}) => {
  const path = process.env.EDUVERSE_SMOKE_LIBRARY_FIXTURE;
  if (!path) throw new Error('Prepare the optional disposable library fixture first.');
  const {tokens} = JSON.parse(await readFile(path, 'ascii')) as {tokens: Record<Actor, string>};
  async function call(actor: Actor, school: string, route: string, expected: number, method = 'GET', body?: object) {
    const secret = tokens[actor];
    if (typeof secret !== 'string' || secret.split('.').length !== 3) throw new Error('Missing synthetic token for ' + actor);
    const headers = new Headers({Authorization: 'Bearer ' + secret});
    if (body) headers.set('Content-Type', 'application/json');
    const response = await fetch(api + school + route, {
      headers, method, body: body ? JSON.stringify(body) : undefined,
      redirect: 'error', signal: AbortSignal.timeout(5_000),
    });
    expect(response.status, actor + ' ' + method + ' ' + route).toBe(expected);
    return response;
  }
  const issuePath = (edition: string, item: string) => '/library/books/' + edition + '/copies/' + item + '/loans';
  const studentHistory = '/my-library/loans';
  const guardianHistory = studentHistory + '/children/' + learner;
  const [staff, student, guardian] = await Promise.all([browser.newContext({baseURL: base}),
    browser.newContext({baseURL: base}), browser.newContext({baseURL: base})]);
  try {
    const manager = await staff.newPage();
    await signIn(manager, 'synthetic-registrar', password('EDUVERSE_SMOKE_PASSWORD'));
    await manager.goto('/workspace/' + cedar + '/library-circulation');
    await manager.getByRole('link', {name: 'Review a new loan'}).click();
    await manager.getByRole('searchbox', {name: 'Title or accession starts with'}).fill(accession);
    await manager.getByRole('button', {name: 'Search copies'}).click();
    await manager.getByRole('button', {name: 'Select ' + title + ' · ' + accession}).click();
    await manager.getByRole('searchbox', {name: 'Borrower name starts with'}).fill('Synthetic Library Learner');
    await manager.getByRole('button', {name: 'Search borrowers'}).click();
    await manager.getByRole('button', {name: /^Select Synthetic Library Learner · ref /}).click();
    const dueField = manager.getByLabel('Due date (school local)');
    const dayAtSchool = await dueField.inputValue();
    expect(dayAtSchool).toMatch(/^\d{4}-\d{2}-\d{2}$/);
    // Choose a future school date so a midnight rollover cannot make the reviewed due date invalid.
    const dueOn = new Date(Date.parse(dayAtSchool + 'T00:00:00Z') + 2 * 86_400_000).toISOString().slice(0, 10);
    await dueField.fill(dueOn);
    const payload = (studentId = learner) => ({operationId: crypto.randomUUID(), studentId, dueOn});
    await call('publisher', willow, '/library/loans/' + otherLoan, 200);
    await call('registrar', willow, issuePath(otherBook, otherCopy), 403, 'POST', payload(otherLearner));
    await call('registrar', cedar, issuePath(otherBook, otherCopy), 404, 'POST', payload());
    await call('registrar', cedar, issuePath(book, copy), 404, 'POST', payload(otherLearner));
    await call('reviewer', cedar, issuePath(book, copy), 403, 'POST', payload());
    await call('guardian', cedar, issuePath(book, copy), 403, 'POST', payload());
    expect(await (await call('student', cedar, studentHistory, 200)).json()).toEqual([]);

    await manager.getByRole('button', {name: 'Review loan'}).click();
    const review = manager.getByRole('region', {name: 'Review this exact loan'});
    await expect(review.getByText(accession, {exact: false})).toBeVisible();
    const issue = review.getByRole('button', {name: 'Issue reviewed loan'});
    await expect(issue).toBeDisabled();
    await review.getByRole('checkbox', {name: /confirm this exact physical copy is issued/}).check();
    await issue.click();
    await expect(manager.getByRole('status').filter({hasText: 'Loan issued for the reviewed copy and borrower'})).toBeVisible();
    await manager.getByRole('link', {name: 'Open exact recorded loan'}).click();
    await expect(manager.getByText('On loan', {exact: true})).toBeVisible();
    const loan = new URL(manager.url()).pathname.split('/').at(-1);
    expect(loan).toMatch(/^[a-f0-9-]{36}$/);
    const returning = '/library/loans/' + loan + '/return';

    await call('registrar', cedar, issuePath(book, copy), 409, 'POST', payload());
    const staffRecord = await (await call('reviewer', cedar, '/library/loans/' + loan, 200)).json();
    expect(staffRecord).toMatchObject({id: loan, bookId: book, copyId: copy, studentId: learner, dueOn, returnedOn: null});
    await call('reviewer', cedar, returning, 403, 'PUT');
    await call('guardian', cedar, returning, 403, 'PUT');
    await call('publisher', willow, returning, 404, 'PUT');
    await call('publisher', cedar, returning, 403, 'PUT');
    await call('guardian', cedar, studentHistory, 404);
    await call('student', cedar, guardianHistory, 404);
    await call('guardian', cedar, studentHistory + '/children/' + unrelated, 404);
    await call('guardian', willow, studentHistory + '/children/' + otherLearner, 404);

    const own = await student.newPage();
    const linked = await guardian.newPage();
    await signIn(own, 'synthetic-report-card-student', password('EDUVERSE_SMOKE_LIBRARY_STUDENT_PASSWORD'));
    await signIn(linked, 'synthetic-new-member', password('EDUVERSE_SMOKE_INVITE_PASSWORD'));
    await own.goto(history);
    await expect(own.getByRole('link', {name: 'Choose a linked child'})).toHaveCount(0);
    await own.getByRole('link', {name: 'View my loans'}).click();
    await expect(own.getByRole('heading', {name: 'My loans', exact: true})).toBeVisible();
    expect((await linked.goto(history + '?view=children&child=' + unrelated))?.status()).toBe(404);
    await linked.goto(history);
    await expect(linked.getByRole('link', {name: 'View my loans'})).toHaveCount(0);
    await linked.getByRole('link', {name: 'Choose a linked child'}).click();
    await linked.getByRole('link', {name: 'View loans for Synthetic Library Learner'}).click();
    await expect(linked.getByRole('heading', {name: 'Loans for Synthetic Library Learner'})).toBeVisible();
    for (const page of [own, linked]) {
      await expect(page.getByRole('heading', {name: title})).toBeVisible();
      await expect(page.getByText('No return recorded', {exact: true})).toBeVisible();
      await expect(page.getByText(accession, {exact: false})).toHaveCount(0);
      await expect(page.getByRole('heading', {name: /Unlinked Volume|Willow Volume/})).toHaveCount(0);
      await expect(page.getByRole('button', {name: /return|renew/i})).toHaveCount(0);
    }
    const ownBefore = await call('student', cedar, studentHistory, 200);
    expect(ownBefore.headers.get('cache-control')).toBe('no-store');
    const record = {cursor: loan, title, author: 'Synthetic Author', issuedOn: staffRecord.issuedOn, dueOn, returnedOn: null};
    expect(await ownBefore.json()).toEqual([record]);
    expect(await (await call('guardian', cedar, guardianHistory, 200)).json()).toEqual([record]);

    await manager.getByText('Review physical return', {exact: true}).click();
    const confirm = manager.getByRole('checkbox', {name: /confirm this exact physical copy has been returned/});
    const submit = manager.getByRole('button', {name: 'Record physical return'});
    expect(await confirm.isChecked()).toBe(false);
    await confirm.check();
    await submit.click();
    await expect(manager.getByText('Returned:', {exact: false})).toBeVisible();
    // Repeating the return is idempotent; the audit fixture checks there is only one event.
    const recordedReturn = await (await call('registrar', cedar, returning, 200, 'PUT')).json();
    expect(recordedReturn.returnedOn).toMatch(/^\d{4}-\d{2}-\d{2}$/);
    for (const page of [own, linked]) {
      expect((await page.reload())?.headers()['cache-control']).toContain('no-store');
      await expect(page.getByRole('heading', {name: title})).toBeVisible();
      await expect(page.getByText('No return recorded', {exact: true})).toHaveCount(0);
    }
    const finalOwn = await (await call('student', cedar, studentHistory, 200)).json();
    expect(finalOwn).toEqual([{...record, returnedOn: recordedReturn.returnedOn}]);
    expect(await (await call('guardian', cedar, guardianHistory, 200)).json()).toEqual(finalOwn);
  } finally {
    await guardian.close();
    await student.close();
    await staff.close();
  }
});

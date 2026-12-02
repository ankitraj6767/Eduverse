// Run only against the opt-in, in-memory loopback fixture and a production build.
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { test } from 'node:test';

const require = createRequire(import.meta.url);
const { encodeReply } = require('next/dist/compiled/react-server-dom-webpack/client.node');
const web = 'http://127.0.0.1:3347', oidc = 'http://127.0.0.1:8347';
const schoolId = '4b015a56-bceb-48ae-bdcd-536e529ee9e6';
const yearId = 'dc8631a2-0982-43d0-aa14-5c945dbfb16b';
const classId = '77ffbbe7-bd89-4554-802e-ea34ea4715fa';
const otherClassId = '6f58fcb6-086d-4bb1-884a-f7f39e5f8f76';
const termId = '09f89d00-680d-4c44-833c-731258061060';
const subjectId = 'a1a3fed4-4ca2-4d02-a147-68e517d67f5a';
const workspace = '/workspace/' + schoolId;
const homework = workspace + '/homework';
const home = (cls) => homework + '?' + new URLSearchParams({ year: yearId, class: cls });
const family = workspace + '/my-homework', learner = workspace + '/student';
const title = 'Synthetic fraction assignment';
const otherTitle = 'Synthetic unrelated-class assignment';
const instructions = 'Compare three example fractions.';
const answer = 'Three quarters is larger than one half.';
const editedAnswer = 'Three quarters is larger than two quarters.';
const comment = 'Show the denominators next time.';
const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/;

function location(response, origin, pathname) {
  const raw = response.headers.get('location');
  assert.ok(raw, 'Redirect should include a location');
  const target = new URL(raw, response.url);
  assert.equal(target.origin, origin);
  assert.equal(target.pathname, pathname);
  return target;
}

function stripHtmlEscapes(value) {
  return value.replaceAll('&amp;', '&');
}

async function signIn(mode) {
  const jar = new Map();
  async function call(path, init = {}) {
    const target = new URL(path, web);
    assert.equal(target.origin, web); // Never send a session cookie to another service.
    const headers = new Headers(init.headers);
    if (jar.size) headers.set('cookie', [...jar].map(([key, value]) => key + '=' + value).join('; '));
    const response = await fetch(target, { ...init, headers, redirect: 'manual', signal: AbortSignal.timeout(10_000) });
    for (const cookie of response.headers.getSetCookie()) {
      const first = cookie.split(';', 1)[0], index = first.indexOf('=');
      if (first.slice(index + 1)) jar.set(first.slice(0, index), first.slice(index + 1));
      else jar.delete(first.slice(0, index));
    }
    return response;
  }
  const login = await call('/auth/login', { method: 'POST', headers: { origin: web } });
  assert.equal(login.status, 303);
  const authorize = location(login, oidc, '/authorize');
  const provider = await fetch(authorize, {
    redirect: 'manual', signal: AbortSignal.timeout(10_000),
    headers: mode ? { cookie: 'fixture-' + mode + '=enabled' } : {},
  });
  assert.ok([302, 303].includes(provider.status));
  const callback = await call(location(provider, web, '/auth/callback'));
  assert.ok([302, 303].includes(callback.status));
  await (await call(location(callback, web, '/workspace'))).text();
  return call;
}

async function read(call, path, status = 200) {
  const response = await call(path);
  assert.equal(response.status, status, new URL(path, web).pathname);
  if (status === 200) {
    assert.match(response.headers.get('cache-control') ?? '', /\bno-store\b/);
    assert.match(response.headers.get('x-robots-tag') ?? '', /\bnoindex\b/);
  }
  return (await response.text()).replaceAll('<!-- -->', '');
}

function workLink(html, kind, text) {
  const attribute = 'aria-label="' + text + '"';
  const link = [...html.matchAll(/<a\b[^>]*>/g)].find(([tag]) => tag.includes(attribute));
  assert.ok(link, 'Expected private ' + kind + ' link: ' + text);
  const href = stripHtmlEscapes(link[0].match(/\bhref="([^"]+)"/)?.[1] ?? '');
  const parsed = new URL(href, web);
  assert.equal(parsed.origin, web);
  return parsed.pathname + parsed.search;
}

test('same class work: signed staff draft → publish → learner revision → feedback release → withdrawal retains staff history', { timeout: 60_000 }, async () => {
  assert.equal(process.env.EDUVERSE_HOMEWORK_ACCEPTANCE, '1', 'Use the documented opt-in synthetic runner.');
  const manifest = JSON.parse(await readFile(new URL('../.next/server/server-reference-manifest.json', import.meta.url), 'utf8'));
  const actionId = (filename, name) => {
    const matches = Object.entries(manifest.node).filter(([, entry]) => entry.filename === filename && entry.exportedName === name);
    assert.equal(matches.length, 1, 'Missing built action: ' + name);
    return matches[0][0];
  };
  const source = 'app/workspace/[schoolId]/';
  const save = actionId(source + 'homework/actions.ts', 'saveHomeworkDraft');
  const changeVisibility = actionId(source + 'homework/actions.ts', 'setHomeworkPublication');
  const submit = actionId(source + 'student/actions.ts', 'submitAnswer');
  const grades = source + 'homework/[homeworkId]/submissions/actions.ts';
  const grade = actionId(grades, 'saveReviewGrade');
  const releaseGrade = actionId(grades, 'changeReviewRelease');
  async function action(call, path, ref, args, values, receipt) {
    const fields = new FormData();
    for (const [key, value] of Object.entries(values)) fields.append(key, value);
    // Invoke the same built Server Action and React transport used by the hydrated form.
    // Do not bypass the Web action or call the fixture's write endpoints directly.
    const response = await call(path, {
      method: 'POST', headers: { origin: web, accept: 'text/x-component', 'Next-Action': ref },
      body: await encodeReply([...args, fields]),
    });
    assert.equal(response.status, 200, 'Expected signed action response');
    assert.match(response.headers.get('content-type') ?? '', /text\/x-component/);
    assert.ok((await response.text()).includes(receipt), 'Missing action outcome: ' + receipt);
  }
  const open = async (call, path, expected, isVisible) => {
    const actual = (await read(call, path)).includes(expected);
    assert.equal(actual, isVisible, expected + (isVisible ? ' should be visible' : ' should not be visible'));
  };
  const create = (cls, heading) => action(staff, home(cls), save, [{ schoolId, yearId, classId: cls }], {
    termId, subjectId, title: heading, instructions, dueOn: '2026-12-31',
  }, 'Homework draft saved.');
  const report = async (cls, heading) => {
    const html = await read(staff, home(cls));
    const url = workLink(html, 'staff review', 'Review submissions for ' + heading);
    const parts = new URL(url, web);
    const match = parts.pathname.match(/\/homework\/([^/]+)\/submissions$/);
    assert.ok(match && uuid.test(match[1]), 'Exact saved homework id should be in the link');
    assert.equal(parts.searchParams.get('class'), cls);
    assert.equal(parts.searchParams.get('year'), yearId);
    return { url, id: match[1] };
  };
  const publish = (cls, item, { published, expectedRevision, confirm = true, receipt }) => action(
    staff, home(cls), changeVisibility, [{ schoolId, yearId, classId: cls }, item.id],
    { published: String(published), expectedRevision: String(expectedRevision), ...(confirm ? { confirm: 'on' } : {}) }, receipt,
  );

  const anonymous = await fetch(web + home(classId), { redirect: 'manual', signal: AbortSignal.timeout(10_000) });
  assert.equal(anonymous.status, 307);
  const [staff, guardian, student] = await Promise.all([signIn(), signIn('family'), signIn('student')]);
  const setup = await read(staff, home(classId));
  assert.ok(setup.includes('New homework draft'));
  assert.ok(setup.includes('Homework Mathematics'));
  assert.ok((await read(guardian, family)).includes('No published homework is available'));
  await open(student, learner, title, false);
  await read(guardian, home(classId), 404);

  await create(classId, title);
  const saved = await report(classId, title);
  await open(guardian, family, title, false);
  await open(student, learner, title, false);
  await publish(classId, saved, { published: true, expectedRevision: 0, confirm: false,
    receipt: 'Confirm that you want to change family portal visibility.' });
  await open(guardian, family, title, false);
  await open(student, learner, title, false);
  await publish(classId, saved, { published: true, expectedRevision: 0, receipt: 'Published for linked families.' });
  await publish(classId, saved, { published: true, expectedRevision: 0, receipt: 'Homework changed.' });

  await create(otherClassId, otherTitle);
  const decoy = await report(otherClassId, otherTitle);
  assert.notEqual(decoy.id, saved.id);
  await publish(otherClassId, decoy, { published: true, expectedRevision: 0, receipt: 'Published for linked families.' });
  const guardianHtml = await read(guardian, family);
  assert.ok(guardianHtml.includes(title) && guardianHtml.includes(instructions));
  assert.ok(guardianHtml.includes('Grade 1') && guardianHtml.includes('Homework Mathematics'));
  assert.ok(!guardianHtml.includes(otherTitle));
  const studentHtml = await read(student, learner);
  assert.ok(!studentHtml.includes(otherTitle));
  const ownUrl = workLink(studentHtml, 'learner assignment', 'Open ' + title);
  assert.equal(new URL(ownUrl, web).searchParams.get('work'), saved.id);
  await open(student, ownUrl, instructions, true);
  await read(student, learner + '?work=' + decoy.id, 404);

  await action(student, ownUrl, submit, [schoolId, saved.id], { answer, expectedRevision: '0' }, 'Your answer was submitted.');
  await action(student, ownUrl, submit, [schoolId, saved.id], { answer: editedAnswer, expectedRevision: '1' }, 'Your answer was submitted.');
  await open(student, ownUrl, editedAnswer, true);
  const roster = await read(staff, saved.url);
  assert.ok(roster.includes('Submission version 2'));
  const exactAnswer = workLink(roster, 'submission', 'Review submission for Fixture Student');
  const retained = await read(staff, exactAnswer);
  assert.ok(retained.includes('Answer version 2') && retained.includes(editedAnswer));
  await open(guardian, family, editedAnswer, false);

  const learnerHtml = await read(student, ownUrl);
  const feedbackLink = [...learnerHtml.matchAll(/<a\b[^>]*href="([^"]+)"[^>]*>View feedback<\/a>/g)];
  assert.equal(feedbackLink.length, 1);
  const feedback = stripHtmlEscapes(feedbackLink[0][1]);
  const studentId = new URL(exactAnswer, web).searchParams.get('student');
  assert.ok(studentId && uuid.test(studentId));
  const review = { schoolId, yearId, classId, homeworkId: saved.id };
  await action(staff, exactAnswer, grade, [review, studentId],
    { submissionRevision: '2', expectedRevision: '0', score: '8', maxScore: '10', comment },
    'Feedback saved as a draft.');
  await open(student, feedback, 'No feedback has been released for this version', true);
  await open(student, feedback, comment, false);
  await action(staff, exactAnswer, releaseGrade, [review, studentId],
    { confirm: 'on', published: 'true', expectedRevision: '1' }, 'Feedback released to this student.');
  await open(student, feedback, comment, true);
  await open(guardian, family, comment, false);
  await read(guardian, feedback, 404);

  await publish(classId, saved, { published: false, expectedRevision: 1, receipt: 'Withdrawn from the family portal.' });
  const stillSaved = await report(classId, title);
  assert.deepEqual(stillSaved, saved);
  await open(guardian, family, title, false);
  await open(student, learner, title, false);
  await read(student, ownUrl, 404);
  await read(student, feedback, 404);
  await read(guardian, exactAnswer, 404);
  const history = await read(staff, exactAnswer);
  assert.ok(history.includes('Answer version 2') && history.includes(editedAnswer) && history.includes(comment));
  assert.ok(!history.includes(answer), 'Retained staff review must be the current saved revision');
});

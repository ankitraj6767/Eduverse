import assert from 'node:assert/strict';
import test from 'node:test';
import { memberLearningCourse, memberLearningCoursePage, memberLearningDetail, memberLearningQuery,
  memberLearningUrl, orderedMemberCourses } from '../lib/member-learning-contracts.ts';

const id = (n: number) => '3aac953d-f0d0-4d26-b7f4-' + String(n).padStart(12, '0');
const course = (n: number) => ({ id: id(n), subjectLabel: 'Local subject', title: 'Synthetic Course', summary: '<em>Literal</em>\nNext line',
  state: 'PUBLISHED', revision: 1, subjectId: id(9), internalNotes: 'ignored' });
const lesson = (n: number) => ({ id: id(n + 10), position: n, title: 'Synthetic lesson ' + n,
  body: 'Line 1\n\t<script>Displayed as text</script>', privateStaffEmail: 'ignored' });

test('member learning URLs only allow exact student or linked child selections and scoped list cursor', () => {
  assert.equal(memberLearningQuery.safeParse({}).success, true);
  assert.equal(memberLearningQuery.safeParse({ view: 'children', childAfter: id(9) }).success, true);
  assert.equal(memberLearningQuery.safeParse({ view: 'self', course: id(1) }).success, true);
  assert.equal(memberLearningQuery.safeParse({ view: 'children', child: id(3), after: id(4), course: id(1) }).success, true);
  for (const invalid of [{ course: id(1) }, { view: 'children', course: id(1) }, { view: 'staff' },
    { view: 'children', after: id(1) }, { view: 'self', child: id(1) }, { view: ['self'] }, { view: 'self', course: id(1).toUpperCase() }]) {
    assert.equal(memberLearningQuery.safeParse(invalid).success, false);
  }
  assert.equal(memberLearningUrl(id(2), { view: 'children', child: id(3), after: id(4), course: id(1) }),
    '/workspace/' + id(2) + '/my-learning?view=children&child=' + id(3) + '&after=' + id(4) + '&course=' + id(1));
});
test('only published summaries and ordered, bounded plain-text lesson bodies enter the member view', () => {
  assert.equal(memberLearningCourse.safeParse({ ...course(1), state: 'DRAFT' }).success, false);
  assert.equal(memberLearningCourse.safeParse({ ...course(1), state: 'ARCHIVED' }).success, false);
  const model = memberLearningDetail.parse({ course: course(1), lessons: [lesson(1), lesson(2)] });
  assert.deepEqual(model.course, { id: id(1), subjectLabel: 'Local subject', title: 'Synthetic Course', summary: '<em>Literal</em>\nNext line' });
  assert.equal(model.lessons[0].body, lesson(1).body);
  assert.ok(!Object.hasOwn(model.lessons[0], 'privateStaffEmail'));
  for (const invalid of [[lesson(2), lesson(1)], [lesson(1), lesson(1)], [lesson(1), { ...lesson(2), id: lesson(1).id }],
    [{ ...lesson(1), position: 0 }], [{ ...lesson(1), body: 'Invisible\u0000' }], [{ ...lesson(1), body: 'a'.repeat(18001) }]]) {
    assert.equal(memberLearningDetail.safeParse({ course: course(1), lessons: invalid }).success, false);
  }
  const page = memberLearningCoursePage.parse([course(1), course(2)]);
  assert.ok(orderedMemberCourses(page)); assert.ok(!orderedMemberCourses(page, id(1))); assert.ok(!orderedMemberCourses(page.toReversed()));
});

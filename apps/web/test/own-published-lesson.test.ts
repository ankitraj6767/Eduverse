import assert from 'node:assert/strict';
import test from 'node:test';
import { ownPublishedLessonCompletionUrl, ownPublishedLessonUrl, selectOwnPublishedLesson } from '../lib/own-published-lesson.ts';

const scope = { course: 'course-b', lesson: 'second' };
const course = { id: scope.course, title: 'Approved fixture course', subjectLabel: 'Science', hidden: 'internal course field' };
const lessons = [
  { id: 'first', position: 1, title: 'Sibling one', body: 'Sibling one body' },
  { id: 'second', position: 2, title: 'Selected lesson', body: '<em>Plain selected body</em>', private: 'staff-only field' },
  { id: 'third', position: 3, title: 'Sibling three', body: 'Sibling three body' },
];
test('only the selected current course and lesson projection enters the focused reader', () => {
  const view = selectOwnPublishedLesson(scope, { course, lessons });
  assert.deepEqual(view, { courseTitle: course.title, subjectLabel: course.subjectLabel,
    lesson: { id: 'second', position: 2, title: 'Selected lesson', body: '<em>Plain selected body</em>' },
    previous: 'first', next: 'third' });
  assert.doesNotMatch(JSON.stringify(view), /Sibling|staff-only|internal course field/);
  assert.equal(selectOwnPublishedLesson({ ...scope, course: 'same-label-other-course' }, { course, lessons }), null);
  assert.equal(selectOwnPublishedLesson({ ...scope, lesson: 'unknown' }, { course, lessons }), null);
  assert.equal(selectOwnPublishedLesson(scope, { course, lessons: [lessons[1], lessons[1]] }), null);
});
test('optional return context never becomes a lesson or household selector', () => {
  const path = '/workspace/school/my-learning/courses/course-b/lessons/second';
  assert.equal(ownPublishedLessonUrl('school', scope.course, scope.lesson), path);
  assert.equal(ownPublishedLessonUrl('school', scope.course, scope.lesson, 'course-a'), path+'?after=course-a');
  for (const bad of ['course-b', 'course-c']) assert.equal(ownPublishedLessonUrl('school', scope.course, scope.lesson, bad), path);
});

test('the explicit completion review keeps only the same course window and lesson', () => {
  const review = '/workspace/school/my-learning/courses/course-b/lessons/second/completion';
  assert.equal(ownPublishedLessonCompletionUrl('school', scope.course, scope.lesson), review);
  assert.equal(ownPublishedLessonCompletionUrl('school', scope.course, scope.lesson, 'course-a'), review + '?after=course-a');
  assert.equal(ownPublishedLessonCompletionUrl('school', scope.course, scope.lesson, 'course-b'), review);
});

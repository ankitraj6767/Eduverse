import { z } from 'zod';
import { calendarDay } from './calendar-event-contracts.ts';

const id = z.uuid().refine((value) => value === value.toLowerCase());
export const ownLessonCompletionTarget = z.object({ schoolId: id, courseId: id, lessonId: id }).strict();
export const learningCompletionItem = z.object({ lessonId: id, completedOn: calendarDay });
export const learningProgressSchema = z.object({
  lessonCount: z.number().int().min(1).max(200), completed: z.array(learningCompletionItem).max(200),
}).refine(({ lessonCount, completed }) => completed.length <= lessonCount &&
  new Set(completed.map((item) => item.lessonId)).size === completed.length);

export type LearningCompletion = z.output<typeof learningCompletionItem>;
export type LearningProgress = z.output<typeof learningProgressSchema>;
export function matchesLearningProgress(progress: LearningProgress, lessons: ReadonlyArray<{ id: string }>) {
  if (progress.lessonCount !== lessons.length) return false;
  const positions = new Map(lessons.map(({ id }, index) => [id, index]));
  return progress.completed.every((item, index) => {
    const pos = positions.get(item.lessonId);
    return pos !== undefined && (!index || pos > (positions.get(progress.completed[index - 1].lessonId) ?? Number.MAX_SAFE_INTEGER));
  });
}

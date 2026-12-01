import { z } from 'zod';

export const PERSONAL_EXAM_PAGE = 30;
const hourMinute = z.string().regex(/^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/);
export const personalExam = z.object({
  id: z.uuid(),
  classLabel: z.string().trim().min(1).max(100),
  section: z.string().trim().min(1).max(80),
  subjectLabel: z.string().trim().min(1).max(100),
  title: z.string().trim().min(1).max(140),
  examOn: z.iso.date(),
  startsAt: hourMinute,
  endsAt: hourMinute,
  room: z.string().trim().min(1).max(100).nullish().transform((value) => value ?? null),
}).refine(({ startsAt, endsAt }) => startsAt < endsAt);
export const personalExamQuery = z.object({ after: z.uuid().optional() });
type PersonalExam = z.output<typeof personalExam>;

export function personalExamCalendarHeadingId(id: string) {
  return 'exam-' + id;
}

export function groupExamsOnPage(exams: readonly PersonalExam[]) {
  const byDate = new Map<string, PersonalExam[]>();
  for (const exam of [...exams].sort((a, b) =>
    a.examOn.localeCompare(b.examOn) || a.startsAt.localeCompare(b.startsAt) ||
    a.endsAt.localeCompare(b.endsAt) || a.title.localeCompare(b.title))) {
    const already = byDate.get(exam.examOn);
    if (already) already.push(exam);
    else byDate.set(exam.examOn, [exam]);
  }
  return [...byDate];
}

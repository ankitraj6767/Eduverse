const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const date = /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/;
const time = /^(?:[01][0-9]|2[0-3]):[0-5][0-9]$/;
const limit = 30;

export type PublishedClassSubjectExam = {
  id: string; title: string; subjectLabel: string; examOn: string; startsAt: string; endsAt: string;
};
type OwnCourseExamSchedule = {
  courseId: string; fromSchoolDay: string; exams: PublishedClassSubjectExam[]; truncated: boolean;
};

function exactKeys(value: unknown, keys: readonly string[]): value is Record<string, unknown> {
  return !!value && typeof value === 'object' && !Array.isArray(value) &&
    Object.keys(value).length === keys.length && keys.every((key) => Object.hasOwn(value, key));
}

function isId(value: unknown): value is string {
  return typeof value === 'string' && value.length === 36 && uuid.test(value);
}

function isDay(value: unknown): value is string {
  if (typeof value !== 'string' || !date.test(value)) return false;
  const day = new Date(value + 'T00:00:00.000Z');
  return Number.isFinite(day.valueOf()) && day.toISOString().slice(0, 10) === value;
}

function isTime(value: unknown): value is string {
  return typeof value === 'string' && time.test(value);
}

function isText(value: unknown, max: number): value is string {
  return typeof value === 'string' && value.length <= max && !!value.trim() && !/\p{Cc}/u.test(value);
}

export function canCheckOwnCourseExams(view: unknown, ownIdentityVerified: boolean, requestedCourse: unknown, verifiedCourse: unknown) {
  return view === 'self' && ownIdentityVerified && isId(requestedCourse) && requestedCourse === verifiedCourse;
}

export function ownCourseExamPageInput(courseId: unknown, search: Record<string, unknown>) {
  if (!isId(courseId) || Object.keys(search).some((key) => key !== 'after' && key !== 'exam')) return null;
  const { after, exam } = search;
  if (after !== undefined && (!isId(after) || after >= courseId)) return null;
  if (exam !== undefined && !isId(exam)) return null;
  return { courseId, after: isId(after) ? after : undefined, ...(isId(exam) ? { exam } : {}) };
}

export function ownCoursePublishedExamsUrl(school: string, course: string, after?: string, exam?: string) {
  const path = '/workspace/' + school + '/my-learning/courses/' + course + '/published-exams';
  const query = new URLSearchParams({ ...(isId(after) && after < course ? { after } : {}), ...(isId(exam) ? { exam } : {}) });
  return query.size ? path + '?' + query : path;
}

export function ownCoursePublishedExamsApiPath(school: string, course: string) {
  if (!isId(school) || !isId(course)) throw new Error('Invalid private exam schedule selection');
  return '/api/v1/schools/' + school + '/my-learning/courses/' + course + '/published-exams';
}

export async function verifiedOwnCoursePublishedExams(response: Response, expectedCourse: string): Promise<OwnCourseExamSchedule | null> {
  const mime = response.headers.get('content-type') ?? '';
  const directives = (response.headers.get('cache-control') ?? '').toLowerCase().split(',').map((part) => part.trim());
  if (response.status !== 200 || response.headers.has('content-range') ||
      !/^application\/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$/i.test(mime.trim()) ||
      !directives.includes('no-store') || directives.includes('public')) {
    void response.body?.cancel().catch(() => {});
    return null;
  }
  let data: unknown;
  try { data = await response.json(); } catch { return null; }
  if (!exactKeys(data, ['courseId', 'fromSchoolDay', 'exams', 'truncated']) ||
      !isId(expectedCourse) || data.courseId !== expectedCourse || !isDay(data.fromSchoolDay) ||
      !Array.isArray(data.exams) || data.exams.length > limit || typeof data.truncated !== 'boolean' ||
      (data.truncated && data.exams.length !== limit)) return null;
  const exams: PublishedClassSubjectExam[] = [];
  const seen = new Set<string>();
  let previous: string | undefined;
  for (const row of data.exams as unknown[]) {
    if (!exactKeys(row, ['id', 'title', 'subjectLabel', 'examOn', 'startsAt', 'endsAt']) ||
        !isId(row.id) || !isText(row.title, 140) || !isText(row.subjectLabel, 100) ||
        !isDay(row.examOn) || row.examOn < data.fromSchoolDay || !isTime(row.startsAt) ||
        !isTime(row.endsAt) || row.startsAt >= row.endsAt || seen.has(row.id) ||
        (exams.length > 0 && row.subjectLabel !== exams[0].subjectLabel)) return null;
    const sortKey = row.examOn + '/' + row.startsAt + '/' + row.id;
    if (previous !== undefined && sortKey <= previous) return null;
    previous = sortKey;
    seen.add(row.id);
    exams.push({ id: row.id, title: row.title, subjectLabel: row.subjectLabel,
      examOn: row.examOn, startsAt: row.startsAt, endsAt: row.endsAt });
  }
  return { courseId: expectedCourse, fromSchoolDay: data.fromSchoolDay, exams, truncated: data.truncated };
}

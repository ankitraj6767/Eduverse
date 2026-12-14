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
  if (!isId(courseId) || Object.keys(search).some((key) => key !== 'after' && key !== 'exam' && key !== 'check')) return null;
  const { after, exam, check } = search;
  if (after !== undefined && (!isId(after) || after >= courseId)) return null;
  if (exam !== undefined && !isId(exam)) return null;
  if (check !== undefined && (check !== 'result' || !isId(exam))) return null;
  return { courseId, after: isId(after) ? after : undefined, ...(isId(exam) ? { exam } : {}),
    ...(check === 'result' ? { checkResult: true as const } : {}) };
}

export function ownCoursePublishedExamsUrl(school: string, course: string, after?: string, exam?: string, checkResult = false) {
  const path = '/workspace/' + school + '/my-learning/courses/' + course + '/published-exams';
  const query = new URLSearchParams({ ...(isId(after) && after < course ? { after } : {}), ...(isId(exam) ? { exam } : {}),
    ...(isId(exam) && checkResult ? { check: 'result' } : {}) });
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
  return parseOwnCoursePublishedExams(data, expectedCourse);
}

export function parseOwnCoursePublishedExams(data: unknown, expectedCourse: string): OwnCourseExamSchedule | null {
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

/** Bounded private response for the exact opt-in result and both scope observations. */
export async function ownCourseExamPrivateJson(response: Response, maxBytes: number): Promise<unknown> {
  const mime = response.headers.get('content-type')?.trim();
  const cache = response.headers.get('cache-control')?.split(',').map((part) => part.trim().toLowerCase());
  const allowed = ['private', 'no-store', 'no-cache', 'max-age=0', 'must-revalidate'];
  if (response.status !== 200 || response.headers.has('content-range') ||
      !mime || !/^application\/json(?:[ \t]*;[ \t]*charset[ \t]*=[ \t]*(?:utf-8|"utf-8"))?$/i.test(mime) ||
      !cache?.includes('no-store') || cache.some((part) => !allowed.includes(part))) {
    void response.body?.cancel().catch(() => {});
    throw Error('Incomplete private own course exam read');
  }
  const reader = response.body?.getReader();
  if (!reader) throw Error('Incomplete private own course exam read');
  try {
    const decoder = new TextDecoder('utf-8', { fatal: true });
    let bytes = 0, raw = '';
    for (;;) {
      const next = await reader.read();
      if (next.done) break;
      bytes += next.value.byteLength;
      if (bytes > maxBytes) throw Error('Oversized private own course exam read');
      raw += decoder.decode(next.value, { stream: true });
    }
    raw += decoder.decode();
    const groups: (Set<string> | null)[] = [];
    let previous = '';
    for (const [token] of raw.matchAll(/"(?:[^"\\]|\\[\s\S])*"|[{}\[\]:]/g)) {
      if (token === '{' || token === '[') {
        if (groups.length >= 3) throw Error('Invalid private own course exam shape');
        groups.push(token === '{' ? new Set() : null);
      } else if (token === '}' || token === ']') {
        if (!groups.length) throw Error('Invalid private own course exam shape');
        groups.pop();
      } else if (token === ':') {
        const keys = groups.at(-1);
        if (!keys || !previous.startsWith('"')) throw Error('Invalid private own course exam field');
        const key = JSON.parse(previous) as string;
        if (keys.has(key)) throw Error('Duplicate private own course exam field');
        keys.add(key);
      }
      previous = token;
    }
    return JSON.parse(raw) as unknown;
  } finally {
    void reader.cancel().catch(() => {});
    reader.releaseLock();
  }
}

export function samePublishedCourseExam(first: PublishedClassSubjectExam, second: PublishedClassSubjectExam) {
  return first.id === second.id && first.title === second.title && first.subjectLabel === second.subjectLabel &&
    first.examOn === second.examOn && first.startsAt === second.startsAt && first.endsAt === second.endsAt;
}

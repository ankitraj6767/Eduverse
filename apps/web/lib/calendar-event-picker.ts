import 'server-only';
import { academicClasses, academicYears } from './api';
import { assignedClasses } from './assigned-class-api';
import { ACADEMICS_READ } from './contracts';

export async function calendarEventPicker(token: string, school: string, permissions: readonly string[], selectedYear?: string) {
  if (permissions.includes(ACADEMICS_READ)) {
    const years = await academicYears(token, school);
    const classes = selectedYear && years.some(({ id }) => id === selectedYear) ? await academicClasses(token, school, selectedYear) : [];
    return { schoolWide: true, years, classes };
  }
  // Assignment data is already scoped to this authenticated member; never probe a broad catalog as a fallback.
  const assignments = await assignedClasses(token, school);
  const years = [...new Map(assignments.map(({ yearId: id, yearLabel: label, startsOn, endsOn }) =>
    [id, { id, label, startsOn, endsOn }])).values()];
  const classes = assignments.filter(({ yearId }) => yearId === selectedYear)
    .map(({ classId: id, yearId, label, section }) => ({ id, yearId, label, section }));
  return { schoolWide: false, years, classes };
}

import { z } from 'zod';

export const assignedClassSchema = z.object({
  yearId: z.uuid(), yearLabel: z.string().min(1).max(100),
  startsOn: z.iso.date(), endsOn: z.iso.date(),
  classId: z.uuid(), label: z.string().min(1).max(100), section: z.string().min(1).max(80),
  attendanceAvailable: z.boolean(), canMarkAttendance: z.boolean(),
}).refine((record) => record.endsOn >= record.startsOn);
export type AssignedClass = z.output<typeof assignedClassSchema>;

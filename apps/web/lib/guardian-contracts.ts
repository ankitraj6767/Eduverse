import { z } from 'zod';

export const GUARDIAN_MANAGE = 'students.guardians.manage';
export const CHILD_PAGE_SIZE = 24;
export const GUARDIAN_PAGE_SIZE = 24;
export const childSchema = z.object({ studentId: z.uuid(), displayName: z.string().min(1).max(160) });
export const guardianSubjectSchema = z.string().min(1).max(255).refine((value) => value.trim().length > 0 && !/[\x00-\x1F\x7F]/.test(value));
const date = z.iso.datetime({ offset: true });
export const guardianLinkSchema = z.object({ subject: guardianSubjectSchema, verifiedAt: date });
export const guardianInviteSchema = z.object({ id: z.uuid(), expiresAt: date, token: z.string().regex(/^[A-Za-z0-9_-]{43}$/) });
export const guardianEmailSchema = z.string().trim().max(254).pipe(z.email());
export type GuardianInvite = z.output<typeof guardianInviteSchema>;

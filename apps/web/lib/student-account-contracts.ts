import { z } from 'zod';

export const STUDENT_ACCOUNT_MANAGE = 'students.accounts.manage';
const instant = z.iso.datetime({ offset: true });
export const studentAccountLinkSchema = z.object({
  subject: z.string().min(1).max(255),
  linkedAt: instant,
  active: z.boolean(),
});
export const studentAccountInviteSchema = z.object({
  id: z.uuid(), expiresAt: instant, token: z.string().regex(/^[A-Za-z0-9_-]{43}$/),
});
export const studentAccountEmailSchema = z.string().trim().max(254).pipe(z.email());
export const studentAccountOperationSchema = z.discriminatedUnion('kind', [
  z.object({ kind: z.literal('invite') }),
  z.object({ kind: z.literal('revoke-link') }),
  z.object({ kind: z.literal('revoke-invite'), inviteId: z.uuid() }),
]);
export type StudentAccountOperation = z.output<typeof studentAccountOperationSchema>;
export type StudentAccountInvite = z.output<typeof studentAccountInviteSchema>;

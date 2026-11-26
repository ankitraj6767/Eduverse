import { z } from 'zod';

export const rotateInputSchema = z.object({
  schoolId: z.uuid(),
  email: z.string().trim().max(254).pipe(z.email()),
});
export const rotatedInvitationSchema = z.object({
  id: z.uuid(),
  expiresAt: z.iso.datetime({ offset: true }),
  token: z.string().regex(/^[A-Za-z0-9_-]{43}$/),
});
export type RotatedInvitation = z.output<typeof rotatedInvitationSchema>;

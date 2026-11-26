import { z } from 'zod';

const slug = z.string().max(63).regex(/^[a-z0-9]+(-[a-z0-9]+)*$/);
const displayName = z.string().trim().min(1).max(160);
export const platformAccessSchema = z.object({ canProvision: z.literal(true) });
export const provisionSchoolSchema = z.object({
  slug,
  displayName,
  brandColor: z.string().regex(/^#[0-9A-Fa-f]{6}$/),
  timezone: z.string().trim().min(1).max(64),
  locale: z.string().trim().min(1).max(35),
  ownerEmail: z.string().trim().max(254).pipe(z.email()),
});
export const provisionedSchoolSchema = z.object({
  id: z.uuid(), slug, displayName, publicEnabled: z.literal(false),
  ownerInvitation: z.object({
    id: z.uuid(),
    expiresAt: z.iso.datetime({ offset: true }),
    token: z.string().regex(/^[A-Za-z0-9_-]{43}$/),
  }),
});
export type ProvisionSchoolInput = z.output<typeof provisionSchoolSchema>;
export type ProvisionedSchool = z.output<typeof provisionedSchoolSchema>;

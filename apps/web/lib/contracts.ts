import { z } from 'zod';

export const slugSchema = z.string().max(63).regex(/^[a-z0-9]+(-[a-z0-9]+)*$/);
export const schoolIdSchema = z.uuid();
export const brandSchema = z.object({
  slug: slugSchema,
  displayName: z.string().trim().min(1).max(160),
  brandColor: z.string().regex(/^#[0-9A-Fa-f]{6}$/),
  timezone: z.string().min(1).max(64),
  locale: z.string().min(1).max(35),
});
export const BRAND_PERMISSION = 'schools.brand.configure';
export const brandConfigurationSchema = brandSchema.extend({
  publicEnabled: z.boolean(),
  brandRevision: z.number().int().min(0).max(Number.MAX_SAFE_INTEGER),
});
const formatName = z.string().trim().min(1).max(160);
export const reviseBrandSchema = z.object({
  displayName: formatName,
  brandColor: brandSchema.shape.brandColor,
  timezone: brandSchema.shape.timezone.trim(),
  locale: brandSchema.shape.locale.trim(),
  publicEnabled: z.boolean(),
  expectedRevision: z.string().regex(/^(?:0|[1-9][0-9]{0,15})$/).transform(Number)
    .pipe(z.number().int().min(0).max(Number.MAX_SAFE_INTEGER - 1)),
});
export const membershipSchema = z.object({
  id: schoolIdSchema, slug: slugSchema, displayName: z.string().trim().min(1).max(160),
  permissions: z.array(z.string().max(80)).default([]),
});
export const studentSchema = z.object({
  id: z.uuid(), studentNumber: z.string().min(1).max(40), displayName: z.string().min(1).max(160),
});
export const cursorSchema = z.string().max(40).regex(/^[A-Za-z0-9._-]*$/);
export const createStudentSchema = z.object({
  studentNumber: z.string().trim().regex(/^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/),
  displayName: z.string().trim().min(1).max(160),
});

export function readableAccent(color: string): string {
  if (!/^#[0-9A-Fa-f]{6}$/.test(color)) return '#385347';
  const rgb = color.slice(1).match(/../g)!.map((hex) => parseInt(hex, 16) / 255);
  const linear = rgb.map((c) => c <= .04045 ? c / 12.92 : ((c + .055) / 1.055) ** 2.4);
  const luminance = linear[0] * .2126 + linear[1] * .7152 + linear[2] * .0722;
  return (1.05 / (luminance + .05)) >= 4.5 ? color : '#385347';
}

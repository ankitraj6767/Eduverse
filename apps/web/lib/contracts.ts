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

const fallbackAccent = '#385347';
function relativeLuminance(color: string): number {
  const rgb = color.slice(1).match(/../g)!.map((hex) => parseInt(hex, 16) / 255);
  const linear = rgb.map((c) => c <= .04045 ? c / 12.92 : ((c + .055) / 1.055) ** 2.4);
  return linear[0] * .2126 + linear[1] * .7152 + linear[2] * .0722;
}

export function readableAccent(color: string): string {
  if (!/^#[0-9A-Fa-f]{6}$/.test(color)) return fallbackAccent;
  return (1.05 / (relativeLuminance(color) + .05)) >= 4.5 ? color : fallbackAccent;
}

// Public school accent is foreground on the page canvas and opaque art
// caption, and background under white button/monogram lettering.
const publicSchoolSurfaces = ['#f8f7f2', '#fffef9', '#ffffff'].map(relativeLuminance);
export function publicSchoolReadableAccent(color: string): string {
  if (!/^#[0-9A-Fa-f]{6}$/.test(color)) return fallbackAccent;
  const accent = relativeLuminance(color);
  return publicSchoolSurfaces.every((surface) => (surface + .05) / (accent + .05) >= 4.5)
    ? color : fallbackAccent;
}

export const ROLE_MANAGE_PERMISSION = 'schools.roles.manage';
export const MAX_ROLE_PERMISSIONS = 32;
export const rolePermissionKeySchema = z.string().min(1).max(80)
  .refine((value) => value.trim() === value && !/[\x00-\x1F\x7F]/.test(value));

export const roleSchema = z.object({
  id: z.uuid(), label: z.string().trim().min(1).max(100),
  permissions: z.array(z.string().min(1).max(80)).max(200),
  revision: z.number().int().min(0).max(Number.MAX_SAFE_INTEGER),
});
export const createRoleSchema = z.object({
  label: roleSchema.shape.label,
  permissions: z.array(rolePermissionKeySchema.refine((key) => key !== ROLE_MANAGE_PERMISSION))
    .max(MAX_ROLE_PERMISSIONS).refine((values) => new Set(values).size === values.length),
});
export const reviseRoleSchema = createRoleSchema.extend({ expectedRevision: reviseBrandSchema.shape.expectedRevision });

export const roleAssignmentSchema = z.object({
  subject: z.string().min(1).max(255).refine((value) => value.trim() === value && !/[\x00-\x1F\x7F]/.test(value)),
  operation: z.enum(['grant', 'revoke']),
});

export const ACADEMICS_READ = 'academics.read';
export const ACADEMICS_MANAGE = 'academics.manage';
const academicDate = z.iso.date().refine((date) => date >= '1900-01-01' && date <= '9999-12-31');
const academicLabel = z.string().trim().min(1).max(100);

const academicYearFields = z.object({ label: academicLabel, startsOn: academicDate, endsOn: academicDate });
export const newAcademicYearSchema = academicYearFields.refine(({ startsOn, endsOn }) => endsOn >= startsOn);
export const academicYearSchema = academicYearFields.extend({ id: z.uuid() });
export const newAcademicClassSchema = z.object({ label: academicLabel, section: z.string().trim().min(1).max(80) });
export const academicClassSchema = newAcademicClassSchema.extend({ id: z.uuid(), yearId: z.uuid() });
export const studentPlacementSchema = z.object({ studentId: z.uuid(), yearId: z.uuid(), classId: z.uuid() });

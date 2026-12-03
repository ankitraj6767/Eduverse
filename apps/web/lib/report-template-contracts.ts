import { z } from 'zod';

export const REPORT_TEMPLATE_CONFIGURE = 'reports.cards.template';
export const REPORT_TEMPLATE_DRAFT = 'reports.cards.draft';
export const REPORT_TEMPLATE_PAGE = 24;
export const reportSections = {
  EXAM_RESULTS: 'Exam results',
  ATTENDANCE_SUMMARY: 'Attendance summary',
  TEACHER_REMARKS: 'Teacher remarks',
  PRINCIPAL_REMARKS: 'Principal remarks',
} as const;
export const reportSectionKinds = Object.keys(reportSections) as (keyof typeof reportSections)[];
const reportSectionKind = z.enum(reportSectionKinds);
const plainText = (max: number) => z.string().trim().min(1).max(max).refine((text) => !/[\p{Cc}\p{Cf}]/u.test(text));
const sectionSchema = z.object({ kind: reportSectionKind, heading: plainText(90) });
const sectionsSchema = z.array(sectionSchema).min(1).max(4)
  .refine((sections) => new Set(sections.map(({ kind }) => kind)).size === sections.length);
const label = plainText(120);
const key = z.string().regex(/^[a-z][a-z0-9-]{0,39}$/);
export const reportTemplateSummary = z.object({
  id: z.uuid(), key, label, version: z.number().int().min(1).max(Number.MAX_SAFE_INTEGER),
});
export const reportTemplateSchema = reportTemplateSummary.extend({ sections: sectionsSchema });
export const reportTemplateEdit = z.object({ label, sections: sectionsSchema });
export const newReportTemplate = reportTemplateEdit.extend({
  key, expectedVersion: z.number().int().min(0).max(Number.MAX_SAFE_INTEGER - 1),
});
export const reportTemplateQuery = z.object({ after: z.uuid().optional(), version: z.uuid().optional(), copy: z.literal('1').optional() })
  .refine(query => !query.copy || !!query.version);

export type ReportTemplate = z.output<typeof reportTemplateSchema>;
export type ReportSection = z.output<typeof sectionSchema>;
export type NewReportTemplate = z.output<typeof newReportTemplate>;

export function reportTemplateUrl(school: string, after?: string, version?: string, copy = false) {
  const query = new URLSearchParams({ ...(after ? { after } : {}), ...(version ? { version } : {}), ...(copy && version ? {copy:'1'} : {}) });
  return '/workspace/' + school + '/report-card-templates' + (query.size ? '?' + query : '');
}

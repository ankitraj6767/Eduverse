import 'server-only';
import { z } from 'zod';
import { ApiError, response } from './api';
import { REPORT_TEMPLATE_PAGE, reportTemplateSchema, reportTemplateSummary, type NewReportTemplate } from './report-template-contracts';

const path = (school: string) => '/api/v1/schools/' + z.uuid().parse(school) + '/report-card-templates';

export async function reportTemplates(token: string, school: string, after?: string) {
  const query = new URLSearchParams({ limit: String(REPORT_TEMPLATE_PAGE + 1), ...(after ? { after: z.uuid().parse(after) } : {}) });
  return z.array(reportTemplateSummary).max(REPORT_TEMPLATE_PAGE + 1)
    .parse(await (await response(path(school) + '?' + query, token)).json());
}
export class IncompleteReportTemplate extends Error {
  constructor() { super('Incomplete exact source template'); }
}
export async function reportTemplate(token: string, school: string, id: string, requireComplete = false) {
  const result = await response(path(school) + '/' + z.uuid().parse(id), token);
  if (requireComplete && (result.status !== 200 || result.headers.has('content-range') ||
      result.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase() !== 'application/json')) {
    void result.body?.cancel().catch(() => {});
    throw new IncompleteReportTemplate();
  }
  const body: unknown = await result.json().catch((error: unknown) => {
    if (requireComplete && error instanceof SyntaxError) throw new IncompleteReportTemplate();
    throw error;
  });
  const parsed = reportTemplateSchema.safeParse(body);
  if (!parsed.success) {
    if (requireComplete) throw new IncompleteReportTemplate();
    throw parsed.error;
  }
  const template = parsed.data;
  if (template.id !== id) throw new Error('Unexpected report template version');
  return template;
}
export async function createReportTemplate(token: string, school: string, input: NewReportTemplate, requireComplete = false) {
  const result = await response(path(school), token, input, 'POST');
  if (result.status !== 201) throw new ApiError(result.status);
  if (requireComplete && (result.headers.has('content-range') ||
      result.headers.get('content-type')?.split(';',1)[0]?.trim().toLowerCase() !== 'application/json')) {
    void result.body?.cancel().catch(() => {});
    throw new Error('Incomplete separate template acknowledgment');
  }
  const template = reportTemplateSchema.parse(await result.json());
  if (template.key !== input.key || template.label !== input.label || template.version !== input.expectedVersion + 1 ||
      template.sections.length !== input.sections.length || template.sections.some((part, index) =>
        part.kind !== input.sections[index].kind || part.heading !== input.sections[index].heading)) {
    throw new Error('Unexpected report template response');
  }
  return template;
}

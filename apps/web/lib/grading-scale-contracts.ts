import { z } from 'zod';

export const SCALE_PAGE = 25;
const key = z.string().regex(/^[a-z][a-z0-9-]{0,39}$/);
const label = z.string().trim().min(1).max(100);
const bandLabel = z.string().trim().min(1).max(24).refine((text) => !/[\p{Cc}\p{Cf}]/u.test(text));
const version = z.number().int().min(1).max(Number.MAX_SAFE_INTEGER);
const percent = z.number().min(0).max(100).refine((number) => Number(number.toFixed(2)) === number);
const decimalPercent = z.string().regex(/^(?:0|[1-9][0-9]{0,2})(?:\.[0-9]{1,2})?$/).transform(Number).pipe(percent);

const bandSchema = z.object({ minimumPercent: percent, gradeLabel: bandLabel });
const bandInput = z.object({ minimumPercent: decimalPercent, gradeLabel: bandLabel });
type Band = z.output<typeof bandSchema>;
const descending = (bands: Band[]) => bands.toSorted((a, b) => b.minimumPercent - a.minimumPercent);
const uniqueCovered = (bands: Band[]) =>
  bands.some((band) => band.minimumPercent === 0) &&
  new Set(bands.map(({ minimumPercent }) => minimumPercent)).size === bands.length &&
  new Set(bands.map(({ gradeLabel }) => gradeLabel.toUpperCase())).size === bands.length;

export const scaleSummarySchema = z.object({ id: z.uuid(), key, label, version });
export const scaleDetailSchema = scaleSummarySchema.extend({
  bands: z.array(bandSchema).min(1).max(20).refine(uniqueCovered).transform(descending),
});
export const scaleDraftSchema = z.object({
  key, label, bands: z.array(bandInput).min(1).max(20).refine(uniqueCovered).transform(descending),
});
export type GradingScale = z.output<typeof scaleDetailSchema>;
export type ScaleDraft = z.output<typeof scaleDraftSchema>;
export const percentLabel = (value: number) => value.toFixed(2) + '%';

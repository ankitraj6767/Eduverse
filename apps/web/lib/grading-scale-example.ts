import type { GradingScale } from './grading-scale-contracts';

const examplePoints = /^(?:0|[1-9][0-9]{0,5})(?:\.[0-9]{1,2})?$/;
function hundredths(input: string): number | null {
  const value = input.trim();
  if (!examplePoints.test(value)) return null;
  const [whole, fraction = ''] = value.split('.');
  return Number(whole) * 100 + Number(fraction.padEnd(2, '0'));
}

export function gradeForExample(
  bands: GradingScale['bands'], points: string, maximum: string,
): string | null {
  const earned = hundredths(points);
  const max = hundredths(maximum);
  if (earned === null || max === null || max === 0 || earned > max) return null;
  // Parsed bands descend and have at most two decimal places. These integer
  // products are at most 999,999,990,000: exact as JavaScript numbers.
  // Match ExamMarks.java, without rounding the observed percentage.
  return bands.find(({ minimumPercent }) =>
    earned * 10000 >= max * Math.round(minimumPercent * 100),
  )?.gradeLabel ?? null;
}

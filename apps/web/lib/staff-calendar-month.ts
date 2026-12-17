const FIRST_MONTH = 1900 * 12;
const LAST_MONTH = 9999 * 12 + 11;

function monthLabel(index: number) {
  const year = Math.floor(index / 12);
  return year + '-' + String(index % 12 + 1).padStart(2, '0');
}

export function staffCalendarMonth(input: unknown) {
  if (typeof input !== 'string' || !/^[1-9][0-9]{3}-(0[1-9]|1[0-2])$/.test(input) || input.length !== 7) return null;
  const year = Number(input.slice(0, 4)), month = Number(input.slice(5));
  const index = year * 12 + month - 1;
  if (index < FIRST_MONTH || index > LAST_MONTH) return null;
  const day = new Date(Date.UTC(year, month, 0)).getUTCDate();
  return {
    month: input,
    from: input + '-01',
    to: input + '-' + String(day).padStart(2, '0'),
    previous: index > FIRST_MONTH ? monthLabel(index - 1) : undefined,
    next: index < LAST_MONTH ? monthLabel(index + 1) : undefined,
  };
}

export function staffCalendarMonthUrl(base: string, month: string, after?: string) {
  return base + '?' + new URLSearchParams({ month, ...(after ? { after } : {}) });
}

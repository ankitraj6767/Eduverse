type SavedZone = { timezone: string; brandRevision: number };

// A review identifies this exact preview, never permission to write or a replacement for native revision checks.
export function schoolTimezoneChange(schoolId: string, current: SavedZone, proposed: string) {
  const next = proposed.trim();
  if (!next || next === current.timezone) return null;
  return { from: current.timezone, to: next, confirmation: JSON.stringify([schoolId, current.brandRevision, current.timezone, next]) };
}

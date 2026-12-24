// Existing private stock capability is authoritative for read/manage; membership
// establishes only the selected current school, not a new client permission rule.
type Membership = { id: string };
type Capability = { canRead: boolean; canManage: boolean };
type CurrentStockAuthority = {
  sessionToken: () => Promise<string | null | undefined>;
  memberships: () => Promise<readonly Membership[]>;
  capability: () => Promise<Capability>;
};

export async function currentStockReadAuthority(token: string, school: string, source: CurrentStockAuthority): Promise<Capability | null> {
  if (!token || await source.sessionToken() !== token) return null;
  const currentMembership = async () => {
    const schools = await source.memberships();
    return await source.sessionToken() === token &&
      new Set(schools.map(row => row.id)).size === schools.length &&
      schools.some(row => row.id === school);
  };
  if (!await currentMembership()) return null;
  const capability = await source.capability();
  if (await source.sessionToken() !== token || !capability.canRead || !await currentMembership()) return null;
  return capability;
}

// The caller supplies the same fail-closed proof for every selected materialized
// read, including absent/empty responses and unavailable-history fallback.
export async function readWithStockAuthority<T>(requireCurrent: () => Promise<Capability>, read: () => Promise<T>): Promise<T> {
  await requireCurrent();
  try { return await read(); }
  finally { await requireCurrent(); }
}

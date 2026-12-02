// V68 exact own-report history does not expose intermediate events or real-world work.
type State = 'OPEN' | 'TRIAGED' | 'IN_PROGRESS' | 'RESOLVED' | 'DECLINED' | 'CANCELLED';
type Basis = { state: State; revision: number; changedAt: string };
const next: Record<State, readonly State[]> = {
  OPEN: ['TRIAGED', 'DECLINED', 'CANCELLED'], TRIAGED: ['IN_PROGRESS', 'DECLINED'],
  IN_PROGRESS: ['RESOLVED'], RESOLVED: [], DECLINED: [], CANCELLED: [],
};
const revisions: Record<State, readonly number[]> = {
  OPEN: [0], TRIAGED: [1], IN_PROGRESS: [2], RESOLVED: [3], DECLINED: [1, 2], CANCELLED: [1],
};
export function compareOwnMaintenanceStatus(before: Basis, current: Basis): 'unchanged' | 'advanced' | 'unverified' {
  const first=Date.parse(before.changedAt), last=Date.parse(current.changedAt);
  if (!revisions[before.state]?.includes(before.revision) || !revisions[current.state]?.includes(current.revision) ||
      !Number.isFinite(first) || !Number.isFinite(last) || last<first || current.revision<before.revision) return 'unverified';
  const delta=current.revision-before.revision;
  if (delta===0) return current.state===before.state&&first===last ? 'unchanged' : 'unverified';
  let reachable:readonly State[]=[before.state];
  for (let step=0;step<delta;step++) reachable=reachable.flatMap(state=>next[state]);
  return reachable.includes(current.state) ? 'advanced' : 'unverified';
}

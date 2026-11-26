import { percentLabel, type GradingScale } from '../../../../lib/grading-scale-contracts';

export function GradeBands({ bands }: { bands: GradingScale['bands'] }) {
  return <div className="table-scroll academic-table" role="region" tabIndex={0} aria-label="Exact grade bands">
    <table><thead><tr><th scope="col">Minimum percentage</th><th scope="col">Grade label</th></tr></thead>
      <tbody>{bands.map((band) => <tr key={band.minimumPercent}><td>{percentLabel(band.minimumPercent)}</td><td>{band.gradeLabel}</td></tr>)}</tbody>
    </table>
  </div>;
}

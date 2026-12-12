'use client';

import { useState } from 'react';
import { gradeForExample } from '../../../../lib/grading-scale-example';
import type { GradingScale } from '../../../../lib/grading-scale-contracts';

export function GradePolicyExample({ bands }: { bands: GradingScale['bands'] }) {
  const [earned, setEarned] = useState('');
  const [maximum, setMaximum] = useState('');
  const [result, setResult] = useState<{ label: string | null }>();
  return <details>
    <summary>Try an example grade before setting the maximum</summary>
    <p>Example only for this exact scale version. This is not an official result or a student record.
      Nothing here is saved or applied to the mark policy.</p>
    <div role="group" aria-label="Private grading example">
      <label>Example points earned
        <input type="text" inputMode="decimal" autoComplete="off" maxLength={9} value={earned}
          onChange={(event) => { setEarned(event.target.value); setResult(undefined); }} />
      </label>
      <label>Example maximum points
        <input type="text" inputMode="decimal" autoComplete="off" maxLength={9} value={maximum}
          onChange={(event) => { setMaximum(event.target.value); setResult(undefined); }} />
      </label>
      <button className="button secondary" type="button" onClick={() =>
        setResult({ label: gradeForExample(bands, earned, maximum) })
      }>Check example grade</button>
      <p role="status">{result ? result.label === null
        ? 'Enter points from 0 to 999999.99 with at most two decimal places. The maximum must be positive and at least the points earned.'
        : 'Example grade: ' + result.label : ''}</p>
    </div>
  </details>;
}

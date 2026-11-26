import { showMinorAmount } from '../../../../../lib/fee-plan-contracts';

export function InvoiceLines({ lines, currency, digits }: {
  lines: Array<{ label: string; dueOn: string; amountMinor: number }>; currency: string; digits: number;
}) {
  return <section className="panel attendance-roster" aria-labelledby="invoice-lines">
    <h2 id="invoice-lines">Installments</h2>
    <div className="table-scroll academic-table" tabIndex={0} role="region" aria-label="Invoice installment table">
      <table><thead><tr><th scope="col">Installment</th><th scope="col">Due date</th><th scope="col">Amount</th></tr></thead>
        <tbody>{lines.map((line, index) => <tr key={index}><td>{line.label}</td>
          <td><time dateTime={line.dueOn}>{line.dueOn}</time></td><td>{showMinorAmount(line.amountMinor, digits, currency)}</td></tr>)}</tbody>
      </table>
    </div>
  </section>;
}

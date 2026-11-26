import type { StaffLoan } from '../../../../lib/library-circulation-contracts';

export function LoanProjection({loan}: {loan:StaffLoan}) {
  return <>
    <p><strong>Copy:</strong> {loan.accessionCode}</p>
    <p><strong>Borrower:</strong> {loan.studentName}</p>
    <p><strong>Issued:</strong> <time dateTime={loan.issuedOn}>{loan.issuedOn}</time></p>
    <p><strong>Due:</strong> <time dateTime={loan.dueOn}>{loan.dueOn}</time></p>
    {loan.returnedOn ? <p><strong>Returned:</strong> <time dateTime={loan.returnedOn}>{loan.returnedOn}</time></p> :
      <p><strong>On loan</strong></p>}
  </>;
}

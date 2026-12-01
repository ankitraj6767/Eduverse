import type { ReactNode } from 'react';
import Link from 'next/link';
import { EduverseMark } from '../../../mark';
import { RevalidatePrivatePage } from '../my-report-cards/print-controls';

const issueClock = new Intl.DateTimeFormat('en-IN', {
  dateStyle: 'medium', timeStyle: 'medium', timeZone: 'UTC', hourCycle: 'h23',
});

export function FamilyInvoiceIssueTime({ issuedAt }: { issuedAt: string }) {
  return <time dateTime={issuedAt}>{issueClock.format(new Date(issuedAt))} UTC</time>;
}

export function FamilyInvoiceFrame({ schoolId, schoolName, title, detail, invoiceAfter, children }: {
  schoolId: string; schoolName: string; title: string; detail?: boolean; invoiceAfter?: string; children: ReactNode;
}) {
  const base = '/workspace/' + schoolId;
  return <div className="page-shell">
    <RevalidatePrivatePage />
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={base}>{schoolName}</Link>
        {detail && <><span aria-hidden="true">/</span><Link prefetch={false} href={base + '/my-invoices' + (invoiceAfter ? '?' + new URLSearchParams({ after: invoiceAfter }) : '')}>My invoices</Link></>}
      </nav>
      <p className="eyebrow">Family portal</p><h1>{title}</h1>
      {children}
    </main>
  </div>;
}

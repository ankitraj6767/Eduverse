import type { ReactNode } from 'react';
import Link from 'next/link';
import { EduverseMark } from '../../../mark';

export function FamilyInvoiceFrame({ schoolId, schoolName, title, detail, children }: {
  schoolId: string; schoolName: string; title: string; detail?: boolean; children: ReactNode;
}) {
  const base = '/workspace/' + schoolId;
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={base}>{schoolName}</Link>
        {detail && <><span aria-hidden="true">/</span><Link href={base + '/my-invoices'}>My invoices</Link></>}
      </nav>
      <p className="eyebrow">Family portal</p><h1>{title}</h1>
      {children}
    </main>
  </div>;
}

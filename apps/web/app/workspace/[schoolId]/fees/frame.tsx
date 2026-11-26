import type { ReactNode } from 'react';
import Link from 'next/link';
import { EduverseMark } from '../../../mark';

export function FeeFrame({ schoolName, schoolId, detail, title, children }: {
  schoolName: string; schoolId: string; title: string; detail?: boolean; children: ReactNode;
}) {
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button type="submit" className="button secondary">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={'/workspace/' + schoolId}>{schoolName}</Link>
        {detail && <><span aria-hidden="true">/</span><Link href={'/workspace/' + schoolId + '/fees'}>Fee plans</Link></>}
      </nav>
      <p className="eyebrow">Fees</p><h1>{title}</h1>
      {children}
    </main>
  </div>;
}

import type { ReactNode } from 'react';
import Link from 'next/link';
import { EduverseMark } from '../../../mark';

export function HomeworkFrame({ schoolId, schoolName, caption, title, children }: {
  schoolId: string; schoolName: string; caption: string; title: string; children: ReactNode;
}) {
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link>
      <form action="/auth/logout" method="post"><button className="button secondary" type="submit">Sign out</button></form></header>
    <main id="content" tabIndex={-1} className="workspace-main">
      <nav className="breadcrumb" aria-label="Breadcrumb"><Link href="/workspace">School workspaces</Link>
        <span aria-hidden="true">/</span><Link href={'/workspace/' + schoolId}>{schoolName}</Link></nav>
      <p className="eyebrow">{caption}</p><h1>{title}</h1>
      {children}
    </main>
  </div>;
}

export function HomeworkPager({ first, next }: { first?: string; next?: string }) {
  return (first || next) ? <nav className="pagination" aria-label="Homework pages">
    {first && <Link className="button secondary" href={first}>First page</Link>}
    {next && <Link className="button secondary" href={next}>Next page <span aria-hidden="true">→</span></Link>}
  </nav> : null;
}

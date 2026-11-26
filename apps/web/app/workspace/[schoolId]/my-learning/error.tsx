'use client';

export default function LearningError({ retry }: { retry: () => void }) {
  return <main id="content" className="center-panel">
    <h1>School learning could not load.</h1>
    <p className="lead">Your school’s course service did not return a usable result. Try again or return to your school workspaces.</p>
    <button className="button" type="button" onClick={retry}>Try again</button>
    <p><a href="/workspace">School workspaces</a></p>
  </main>;
}

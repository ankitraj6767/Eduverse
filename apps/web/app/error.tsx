'use client';

export default function ErrorView({ reset }: { reset: () => void }) {
  return <main id="content" className="center-panel">
    <p className="eyebrow">Temporarily unavailable</p><h1>We couldn’t load this page.</h1><p className="lead">Try again shortly.</p><button className="button" onClick={reset}>Try again</button>
  </main>;
}

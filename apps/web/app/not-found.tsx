import Link from 'next/link';

export default function NotFound() {
  return <main id="content" className="center-panel"><p className="eyebrow">Page not found</p><h1>This page isn’t available.</h1><p className="lead">Check the link your school shared with you, or return to Eduverse.</p><Link href="/" className="button">Back to Eduverse</Link></main>;
}

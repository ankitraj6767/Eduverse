import Link from 'next/link';
import { EduverseMark, OrbitArtwork } from './mark';

export default function Home() {
  return <div className="page-shell">
    <header className="masthead"><Link className="wordmark" href="/"><EduverseMark />Eduverse</Link><Link className="text-link" href="/workspace">School workspace <span aria-hidden="true">↗</span></Link></header>
    <main id="content" className="home-grid">
      <div className="hero-copy">
        <p className="eyebrow">The school platform</p>
        <h1>One place for<br />school life.</h1>
        <p className="lead">Find your school’s public website or sign in to the workspace your school has given you access to.</p>
        <Link href="/workspace" className="button">Open school workspace <span aria-hidden="true">→</span></Link>
        <section className="lookup" aria-labelledby="school-lookup">
          <h2 id="school-lookup">Looking for your school?</h2>
          <form action="/find-school" method="get">
            <label htmlFor="school-slug">School website code</label>
            <div className="input-row"><input id="school-slug" name="school" maxLength={63} pattern="[a-z0-9]+(-[a-z0-9]+)*" placeholder="school-code" required /><button className="button secondary" type="submit">Find school</button></div>
          </form>
        </section>
      </div>
      <div className="art-panel"><OrbitArtwork /><span className="art-label">EDUVERSE / SCHOOLS</span></div>
    </main>
    <footer className="footer"><span>Eduverse</span><span>One platform. A distinct home for each school.</span></footer>
  </div>;
}

export function EduverseMark() {
  return <svg viewBox="0 0 40 40" width="36" height="36" className="mark" aria-hidden="true">
    <rect x="1" y="1" width="38" height="38" rx="12" fill="currentColor" />
    <path d="M10 14c4-1 7 0 10 3 3-3 6-4 10-3v12c-4-1-7 0-10 3-3-3-6-4-10-3V14Zm10 3v12" fill="none" stroke="#fff" strokeWidth="1.8" strokeLinejoin="round" />
  </svg>;
}

export function OrbitArtwork() {
  return <svg aria-hidden="true" viewBox="0 0 600 420" preserveAspectRatio="xMidYMid slice" className="orbit-art">
    <defs><pattern id="eduverse-grid" width="32" height="32" patternUnits="userSpaceOnUse"><path d="M32 0H0v32" fill="none" stroke="currentColor" opacity=".13" /></pattern></defs>
    <path fill="url(#eduverse-grid)" d="M0 0h600v420H0z" />
    <g transform="translate(300 210)" fill="none" stroke="currentColor">
      <circle r="140" opacity=".15" /><circle r="105" opacity=".23" /><circle r="68" opacity=".2" />
      <ellipse rx="180" ry="61" transform="rotate(-35)" opacity=".4" /><ellipse rx="180" ry="61" transform="rotate(35)" opacity=".4" />
      <circle cx="132" cy="-47" r="7" fill="currentColor" stroke="none" />
      <circle cx="-89" cy="86" r="4" fill="currentColor" stroke="none" />
    </g>
    <g transform="translate(248 158)" stroke="currentColor" strokeWidth="2" fill="none">
      <rect width="104" height="104" rx="26" className="art-tile" />
      <path d="M23 35c11-3 20-1 29 8 9-9 18-11 29-8v34c-11-3-20-1-29 8-9-9-18-11-29-8V35Zm29 8v34" strokeLinejoin="round" />
    </g>
    <path d="M83 65h20m-10-10v20m410 260h20m-10-10v20" stroke="currentColor" opacity=".5" />
  </svg>;
}

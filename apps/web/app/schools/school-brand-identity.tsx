import type { CSSProperties } from 'react';
import { publicSchoolReadableAccent } from '../../lib/contracts';
import { OrbitArtwork } from '../mark';

export function schoolBrandStyle(color: string): CSSProperties {
  return { '--brand': publicSchoolReadableAccent(color), '--school-color': color } as CSSProperties;
}

export function SchoolWordmark({ name }: { name: string }) {
  const initials = name.split(/\s+/u).slice(0, 2).map((word) => [...word][0]).join('').toLocaleUpperCase();
  return <><span className="monogram" aria-hidden="true">{initials}</span><span>{name}</span></>;
}

export function SchoolBrandArtwork({ name }: { name: string }) {
  return <div className="art-panel school-art"><OrbitArtwork /><span className="art-label">{name}</span></div>;
}

export function SchoolBrandDetails({ timezone, locale }: { timezone: string; locale: string }) {
  return <dl><div><dt>Time zone</dt><dd>{timezone.replaceAll('_', ' ')}</dd></div><div><dt>Language region</dt><dd>{locale}</dd></div></dl>;
}

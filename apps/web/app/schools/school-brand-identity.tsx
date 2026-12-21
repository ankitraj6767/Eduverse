import { publicSchoolCopy, type PublicSchoolCopy } from '../../lib/public-school-language';
import type { CSSProperties } from 'react';
import { publicSchoolReadableAccent } from '../../lib/contracts';
import { OrbitArtwork } from '../mark';

export function schoolBrandStyle(color: string): CSSProperties {
  return { '--brand': publicSchoolReadableAccent(color), '--school-color': color } as CSSProperties;
}

export function SchoolWordmark({ name, nameLanguage }: { name: string; nameLanguage?: string }) {
  const initials = name.split(/\s+/u).slice(0, 2).map((word) => [...word][0]).join('').toLocaleUpperCase();
  return <><span className="monogram" aria-hidden="true">{initials}</span><span lang={nameLanguage}>{name}</span></>;
}

export function SchoolBrandArtwork({ name, nameLanguage }: { name: string; nameLanguage?: string }) {
  return <div className="art-panel school-art"><OrbitArtwork /><span className="art-label" lang={nameLanguage}>{name}</span></div>;
}

export function SchoolBrandDetails({ timezone, locale, copy = publicSchoolCopy() }: { timezone: string; locale: string; copy?: PublicSchoolCopy }) {
  return <dl><div><dt>{copy.timezone}</dt><dd>{timezone.replaceAll('_', ' ')}</dd></div><div><dt>{copy.locale}</dt><dd>{locale}</dd></div></dl>;
}

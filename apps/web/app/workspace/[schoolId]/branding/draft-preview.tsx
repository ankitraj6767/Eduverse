import { brandSchema, publicSchoolReadableAccent } from '../../../../lib/contracts';
import { SchoolBrandArtwork, SchoolBrandDetails, SchoolWordmark, schoolBrandStyle } from '../../../schools/school-brand-identity';

type PreviewBrand = Readonly<{
  displayName: string;
  brandColor: string;
  timezone: string;
  locale: string;
  publicEnabled: boolean;
}>;

export function BrandingDraftPreview({ draft, published }: { draft: PreviewBrand; published: boolean }) {
  const name = brandSchema.shape.displayName.safeParse(draft.displayName);
  const color = brandSchema.shape.brandColor.safeParse(draft.brandColor);
  const locale = brandSchema.shape.locale.trim().safeParse(draft.locale);
  const zone = brandSchema.shape.timezone.trim().safeParse(draft.timezone);
  const label = name.success ? name.data : 'School display name';
  return <details className="branding-form" style={{marginBlockStart:'1.5rem'}}>
    <summary><strong>Preview draft branding</strong></summary>
    <p className="hint">Private preview of the school page identity, not the full website. Draft changes appear here as you edit. Saving is required to change the live page. The school still validates local settings when you save.</p>
    {color.success ? <div className="panel" style={schoolBrandStyle(color.data)}>
      <p className="eyebrow">Private preview</p>
      <p className="wordmark school-wordmark"><SchoolWordmark name={label}/></p>
      <div className="home-grid school-hero" style={{paddingBlock:'1rem'}}>
        <div className="hero-copy"><h2>{label}</h2>
          <p className="hint">Visitors will {draft.publicEnabled ? 'be able to open' : 'not be able to open'} the school page if these settings are saved.</p>
          {draft.publicEnabled !== published && <p className="hint">This visibility change is not yet saved.</p>}
        </div>
        <SchoolBrandArtwork name={label}/>
      </div>
      <div className="school-information">
        <h2>Local details</h2>
        <SchoolBrandDetails timezone={zone.success ? zone.data : 'Enter a time zone'} locale={locale.success ? locale.data : 'Enter a language tag'}/>
      </div>
      {color.data.toLowerCase() !== publicSchoolReadableAccent(color.data).toLowerCase() &&
        <p className="hint">The selected color stays in the artwork. The public page uses a darker text and button accent for readability.</p>}
    </div> : <p className="hint">Select a valid brand color to preview the public appearance.</p>}
  </details>;
}

import type {Metadata} from 'next';
import {ACADEMICS_READ} from '../../../../lib/contracts';
import {CLASS_TERMINOLOGY,SECTION_TERMINOLOGY} from '../../../../lib/staff-terminology-contracts';
import {HomeworkFrame} from '../homework/frame';
import {staffTerminologyAccess} from './access';
import {StaffTerminologyForm,StaffTerminologyLabelsView} from './form';

export const metadata:Metadata={title:'Staff academic terminology',robots:{index:false,follow:false}};
export const dynamic='force-dynamic';

export default async function StaffTerminologySettings({params}:{params:Promise<{schoolId:string}>}){
  const {school,terminology,canConfigure}=await staffTerminologyAccess((await params).schoolId);
  return <HomeworkFrame schoolId={school.id} schoolName={school.displayName} caption="Private staff presentation" title="Staff academic terminology">
    <p className="lead">Choose approved labels for the staff Academics class screen. These settings do not translate content,
      rename school records, change permissions or affect public branding.</p>
    {school.permissions.includes(ACADEMICS_READ)&&<p><a href={'/workspace/'+school.id+'/academics'}>Open Academic setup</a></p>}
    <section className="panel" aria-labelledby="staff-terminology-current">
      <h2 id="staff-terminology-current">Current staff display labels</h2>
      <p>School locale {terminology.schoolLocale} · Terminology revision {terminology.revision}.</p>
      <StaffTerminologyLabelsView labels={terminology.labels}/>
      <p>Configured choices: {CLASS_TERMINOLOGY[terminology.profile.classTerm][0]} and {SECTION_TERMINOLOGY[terminology.profile.sectionTerm][0]}.</p>
      {!terminology.appliesToLocale&&<p>The current school locale does not use these choices. The existing built-in labels still appear.
        The configured choices are retained and no translation is performed.</p>}
    </section>
    {canConfigure&&terminology.revision<Number.MAX_SAFE_INTEGER?<section className="panel" aria-labelledby="staff-terminology-edit">
      <h2 id="staff-terminology-edit">Configure staff display terms</h2>
      <StaffTerminologyForm school={school.id} prior={terminology}/>
    </section>:!canConfigure&&<p>This account can view the display labels but cannot configure them.</p>}
  </HomeworkFrame>;
}

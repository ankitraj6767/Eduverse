import 'server-only';

import {sessionToken} from '../../../../lib/auth';
import {getEffectiveQuickLinks} from '../../../../lib/workspace-quick-links-api';
import {effectiveQuickLinkHrefs,WORKSPACE_QUICK_LINKS_READ} from '../../../../lib/workspace-quick-links-contracts';
import styles from './quick-links.module.css';

export async function PinnedWorkspaceLinks({school,permissions}:{
  school:string;permissions:readonly string[];
}){
  if(!permissions.includes(WORKSPACE_QUICK_LINKS_READ))return null;
  const token=await sessionToken().catch(()=>null);
  if(!token)return null;
  const destinations=await getEffectiveQuickLinks(token,school).then(({links})=>effectiveQuickLinkHrefs(school,links,permissions))
    .catch(()=>[]);
  if(!destinations.length)return null;
  return <nav aria-label="Pinned school tools" className={styles.pinned}>
    <ul role="list">{destinations.map(({code,label,href})=><li key={code}>
      <a className="button secondary" href={href}>{label}</a>
    </li>)}</ul>
  </nav>;
}

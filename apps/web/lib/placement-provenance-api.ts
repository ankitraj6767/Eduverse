import 'server-only';

import {response} from './api';
import {placementProvenance,placementProvenanceScope,type PlacementProvenanceScope} from './placement-provenance-contracts';

export class IncompletePlacementProvenance extends Error {
  constructor(){super('Incomplete placement provenance');}
}

export async function getPlacementProvenance(token:string,raw:PlacementProvenanceScope) {
  const {school,year,cls,student}=placementProvenanceScope.parse(raw);
  const path='/api/v1/schools/'+school+'/academic-years/'+year+'/classes/'+cls+'/students/'+student+'/placement-provenance';
  const result=await response(path,token);
  // Only a complete exact projection can establish presence or absence of a promotion.
  const media=result.headers.get('Content-Type')?.split(';',1)[0]?.trim().toLowerCase();
  if(result.status!==200||result.headers.has('Content-Range')||media!=='application/json'){
    await result.body?.cancel().catch(()=>{});
    throw new IncompletePlacementProvenance();
  }
  return placementProvenance.parse(await result.json());
}

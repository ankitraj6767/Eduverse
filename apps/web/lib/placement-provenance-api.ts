import 'server-only';

import {response} from './api';
import {placementProvenance,placementProvenanceScope,type PlacementProvenanceScope} from './placement-provenance-contracts';

export async function getPlacementProvenance(token:string,raw:PlacementProvenanceScope) {
  const {school,year,cls,student}=placementProvenanceScope.parse(raw);
  const path='/api/v1/schools/'+school+'/academic-years/'+year+'/classes/'+cls+'/students/'+student+'/placement-provenance';
  return placementProvenance.parse(await(await response(path,token)).json());
}

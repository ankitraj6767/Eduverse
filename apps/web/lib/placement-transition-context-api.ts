import 'server-only';
import {response} from './api';
import {placementTransitionContext,placementTransitionScope,type PlacementTransitionScope} from './placement-transition-context';

export class IncompletePlacementTransitionContext extends Error {
  constructor(){super('Incomplete placement transition context');}
}

export async function readPlacementTransitionContext(token:string,raw:PlacementTransitionScope){
  const {school,year,cls,student}=placementTransitionScope.parse(raw);
  const path='/api/v1/schools/'+school+'/academic-years/'+year+'/classes/'+cls+'/students/'+student+'/placement-transition-context';
  const result=await response(path,token);
  if(result.status!==200||result.headers.has('Content-Range')||
      !result.headers.get('cache-control')?.split(',').some(value=>value.trim().toLowerCase()==='no-store')){
    await result.body?.cancel().catch(()=>{});
    throw new IncompletePlacementTransitionContext();
  }
  return placementTransitionContext.parse(await result.json());
}

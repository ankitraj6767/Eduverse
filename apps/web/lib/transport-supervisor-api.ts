import 'server-only';
import {response} from './api';
import {transportId} from './transport-staff-contracts';
import {TRANSPORT_SUPERVISOR_PAGE,revokedTransportSupervisorGrant,verifyActiveTransportGrants} from './transport-supervisor-contracts';

const routeGrants=(school:string,route:string)=>'/api/v1/schools/'+transportId.parse(school)+'/transport/routes/'+transportId.parse(route)+'/supervisors';

export async function activeRouteSupervisorGrants(token:string,school:string,route:string,after?:string) {
  const cursor=transportId.optional().parse(after);
  const query=new URLSearchParams({limit:String(TRANSPORT_SUPERVISOR_PAGE+1),...(cursor?{after:cursor}:{})});
  const path=routeGrants(school,route)+'?'+query;
  return verifyActiveTransportGrants(await (await response(path,token)).json(),cursor);
}

export async function revokeExactRouteSupervisorGrant(token:string,school:string,route:string,id:string,subject:string) {
  const result=await response(routeGrants(school,route)+'/'+transportId.parse(id)+'/revoke',token,undefined,'PUT');
  const receipt=revokedTransportSupervisorGrant.parse(await result.json());
  if(result.status!==200||receipt.id!==id||receipt.subject!==subject)throw new Error('Exact grant revocation not confirmed');
}

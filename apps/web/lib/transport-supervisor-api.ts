import 'server-only';
import {response} from './api';
import {transportId} from './transport-staff-contracts';
import {TRANSPORT_SUPERVISOR_PAGE,verifyActiveTransportGrants} from './transport-supervisor-contracts';

export async function activeRouteSupervisorGrants(token:string,school:string,route:string,after?:string) {
  const cursor=transportId.optional().parse(after);
  const query=new URLSearchParams({limit:String(TRANSPORT_SUPERVISOR_PAGE+1),...(cursor?{after:cursor}:{})});
  const path='/api/v1/schools/'+transportId.parse(school)+'/transport/routes/'+transportId.parse(route)+'/supervisors?'+query;
  return verifyActiveTransportGrants(await (await response(path,token)).json(),cursor);
}

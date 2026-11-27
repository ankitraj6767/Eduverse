'use server';

import {headers} from 'next/headers';
import {appOrigin,key} from '../../../../lib/auth';
import {checkExactReportAvailability} from '../../../../lib/family-report-availability-api';
import type {ReportAvailabilityState} from '../../../../lib/family-report-availability-contracts';
import {reportAvailabilitySession} from '../../../../lib/family-report-availability-session';
import {openReportAvailability} from '../../../../lib/family-report-availability-ticket';

export async function viewReportAvailability(ticket:string,_previous:ReportAvailabilityState,_fields:FormData):Promise<ReportAvailabilityState>{
  const unavailable={kind:'unavailable'} as const;
  try{
    if((await headers()).get('origin')!==appOrigin())return unavailable;
    const session=await reportAvailabilitySession();
    if(!session)return unavailable;
    const scope=await openReportAvailability(key(),session.binding,ticket);
    if(!scope)return unavailable;
    // The sealed selection came from the exact authorized report surface.
    // V106 independently verifies the current active tenant, own/linked account,
    // original recipient generation and released delivery without another discovery read.
    return await checkExactReportAvailability(session.token,scope);
  }catch{return unavailable;}
}

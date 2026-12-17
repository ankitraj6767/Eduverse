export type ExactOwnCancellation = {school:string; category:string; facility:string; reservation:string};
type Attempt={attempt:number; target:ExactOwnCancellation};
type Pending=Attempt & {kind:'reviewing'|'submitting'|'unconfirmed'|'checking'};
type Review={selection:string; startsAt:string; endsAt:string; timezone:string};
export type OwnCancellationFence=Pending | (Attempt & {kind:'ready'; review:Review});
type Step=
  | {type:'hide'}
  | ({type:'review'} & Attempt)
  | {type:'review-ready'; attempt:number; review:Review}
  | {type:'review-failed'|'close-review'|'submit'|'check'; attempt:number}
  | {type:'write-result'|'check-result'; attempt:number; verified:boolean};

export function ownCancellationStep(current:OwnCancellationFence|undefined, step:Step):OwnCancellationFence|undefined {
  if(step.type==='hide'){
    if(current?.kind==='reviewing'||current?.kind==='ready')return undefined; // no write began
    return current&&(current.kind==='submitting'||current.kind==='checking')?{...current,kind:'unconfirmed'}:current;
  }
  if(step.type==='review')return current??{kind:'reviewing',attempt:step.attempt,target:step.target};
  if(!current||current.attempt!==step.attempt)return current;
  switch(step.type){
    case 'review-ready': return current.kind==='reviewing'?{...current,kind:'ready',review:step.review}:current;
    case 'review-failed': return current.kind==='reviewing'?undefined:current;
    case 'close-review': return current.kind==='ready'?undefined:current;
    case 'submit': return current.kind==='ready'?{kind:'submitting',attempt:current.attempt,target:current.target}:current;
    case 'check': return current.kind==='unconfirmed'?{...current,kind:'checking'}:current;
    case 'write-result':
      if(!['submitting','unconfirmed','checking'].includes(current.kind))return current;
      return step.verified?undefined:current.kind==='submitting'?{...current,kind:'unconfirmed'}:current;
    case 'check-result':
      if(current.kind==='checking')return step.verified?undefined:{...current,kind:'unconfirmed'};
      return current.kind==='unconfirmed'&&step.verified?undefined:current;
    default: return current;
  }
}
export type OwnCancellationStep=Step;

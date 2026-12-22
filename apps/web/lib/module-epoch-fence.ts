import {createHash,randomUUID} from 'node:crypto';

type Entry={epoch:string;phase:'free'|'active'|'held';revision:number;operation?:string;attempt?:string;updated:number};
type Attempt={scope:string;attempt:string};
/** Process-local coordination only. Native exact revision/CAS and grant checks
 * remain authoritative across workers, clients and restarts. No access token,
 * school identity, recipient or module key is stored in the map. */
export function createModuleEpochFence(max=2048,clock=Date.now){
  const entries=new Map<string,Entry>();
  const scope=(school:string,module:string)=>createHash('sha256').update(school.toLowerCase()+'\0'+module).digest('hex');
  const fresh=(revision:number):Entry=>({epoch:randomUUID(),phase:'free',revision,updated:clock()});
  function prune(){
    const cutoff=clock()-15*60_000;
    for(const [s,v] of entries)if(v.phase==='free'&&v.updated<cutoff)entries.delete(s);
  }
  function ensure(s:string,revision:number){
    let entry=entries.get(s);
    if(!entry){prune();if(entries.size>=max)return null;entry=fresh(revision);entries.set(s,entry);}
    return entry;
  }
  return {
    // Only after a fresh authoritative module revision read. A held previous
    // CAS can no longer commit if the revision has strictly advanced. This
    // does not certify that the held operation itself committed.
    observe(school:string,module:string,revision:number){
      const s=scope(school,module);let v=ensure(s,revision);if(!v)return null;
      if(v.phase==='held'&&revision>v.revision){v=fresh(revision);entries.set(s,v);}
      if(v.phase!=='free')return null;
      if(revision>v.revision){v=fresh(revision);entries.set(s,v);}
      if(revision<v.revision)return null;
      v.updated=clock();return v.epoch;
    },
    // Legacy uses its own exact CAS revision. Reviewed uses the opaque epoch
    // issued at a fresh native review. Both invalidate all old review epochs
    // the instant a potential mutation begins.
    begin(school:string,module:string,revision:number,epoch?:string,operation?:string):Attempt|null{
      const s=scope(school,module),v=ensure(s,revision);
      if(!v||v.phase!=='free'||revision<v.revision||(epoch!==undefined&&epoch!==v.epoch))return null;
      if(epoch!==undefined&&revision!==v.revision)return null;
      const attempt=randomUUID();
      entries.set(s,{epoch:randomUUID(),phase:'active',revision,operation,attempt,updated:clock()});
      return {scope:s,attempt};
    },
    settle(attempt:Attempt,kind:'known'|'uncertain',observedRevision?:number){
      const v=entries.get(attempt.scope);
      if(!v||v.attempt!==attempt.attempt)return false;
      entries.set(attempt.scope,kind==='known'?fresh(Math.max(v.revision,observedRevision??v.revision)):
        {...v,phase:'held',updated:clock()});
      return true;
    },
    // Only exact historical native GET proof of this same reviewed operation
    // may release an active/held scope without a new observed revision.
    verify(school:string,module:string,operation:string,recordedRevision:number){
      const s=scope(school,module),v=entries.get(s);
      if(!v||v.operation!==operation||v.phase==='free'||recordedRevision!==v.revision+1)return false;
      entries.set(s,fresh(recordedRevision));return true;
    }
  };
}
type Fence=ReturnType<typeof createModuleEpochFence>;
const symbol=Symbol.for('eduverse.module-review-fence.v1');
const runtime=globalThis as unknown as Record<symbol,Fence|undefined>;
export const moduleEpochFence=runtime[symbol]??(runtime[symbol]=createModuleEpochFence());

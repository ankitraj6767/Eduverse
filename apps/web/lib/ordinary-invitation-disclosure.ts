// UI-only disclosure lifetime. The server returns the original code once;
// never retain it in the action status or browser persistence.
export type OrdinaryInviteDisclosure={id:string;token:string;expiresAt:string};
export function createInvitationDisclosure(show:(value:OrdinaryInviteDisclosure)=>void,erase:()=>void){
 let generation=0;
 const clear=()=>{generation++;erase();};
 return {
   begin(){clear();return generation;},
   clear,
   receive(epoch:number,value:OrdinaryInviteDisclosure,visible:boolean){
     if(epoch!==generation||!visible)return false;
     // One delivery per generation; a duplicate completion cannot repaint.
     generation++;show(value);return true;
   },
 };
}
export function bindInvitationDisclosure(disclosure:ReturnType<typeof createInvitationDisclosure>,
  win:Pick<Window,'addEventListener'|'removeEventListener'>,doc:Pick<Document,'addEventListener'|'removeEventListener'|'visibilityState'>){
 const clear=()=>disclosure.clear();
 const hidden=()=>{if(doc.visibilityState!=='visible')clear();};
 win.addEventListener('pagehide',clear);doc.addEventListener('visibilitychange',hidden);
 return ()=>{win.removeEventListener('pagehide',clear);doc.removeEventListener('visibilitychange',hidden);clear();};
}

export class IncompleteApprovedSports extends Error {}

type SportScope={schoolId:string;studentId:string};
export function approvedSportsPath(scope:SportScope,after?:string){
  const path='/workspace/'+scope.schoolId+'/students/'+scope.studentId+'/recognition/approved-sports';
  return after?path+'?'+new URLSearchParams({after}):path;
}
export function approvedSportsKeyset<T extends {id:string;kind:string;state:string;revision:number}>(
  rows:readonly T[],limit:number,after?:string,
){
  let previous=after??'';
  if(rows.length>limit+1)throw new IncompleteApprovedSports();
  for(const row of rows){
    if(row.kind!=='SPORT'||row.state!=='APPROVED'||row.revision!==1||row.id<=previous)
      throw new IncompleteApprovedSports();
    previous=row.id;
  }
  const visible=rows.slice(0,limit);
  return {visible,next:rows.length>limit?visible.at(-1)?.id:undefined};
}

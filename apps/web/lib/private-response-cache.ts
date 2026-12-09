// Private native reads use bare no-store. A comma inside a quoted directive value
// is not a list separator (RFC 9111 §5.2 / RFC 9110 §5.6.4).
export function hasBareNoStore(value:string|null):boolean{
  if(value===null)return false;
  const directive=/([!#$%&'*+.^_|~\x60A-Za-z0-9-]+)(?:=([!#$%&'*+.^_|~\x60A-Za-z0-9-]+|"(?:[\x09\x20\x21\x23-\x5b\x5d-\x7e\x80-\xff]|\\[\x09\x20-\x7e\x80-\xff])*"))?[ \t]*(,|$)/y;
  let found=false;
  for(let offset=0;offset<value.length;){
    const start=value[offset];
    if(start===','||start===' '||start==='\t'){offset++;continue;}
    directive.lastIndex=offset;
    const next=directive.exec(value);
    if(!next||directive.lastIndex===offset)return false;
    if(next[1]?.toLowerCase()==='no-store'){
      if(next[2]!==undefined)return false;
      found=true;
    }
    offset=directive.lastIndex;
  }
  return found;
}

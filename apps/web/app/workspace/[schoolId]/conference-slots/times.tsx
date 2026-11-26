export function ConferenceTimes({start,end,timezone}:{start:string;end:string;timezone:string}){
  const format=new Intl.DateTimeFormat('en-GB',{timeZone:timezone,calendar:'gregory',day:'numeric',month:'short',
    year:'numeric',hour:'2-digit',minute:'2-digit',hourCycle:'h23',timeZoneName:'shortOffset'});
  return <p><time dateTime={start}>{format.format(new Date(start))}</time> to{' '}
    <time dateTime={end}>{format.format(new Date(end))}</time> · {timezone}</p>;
}

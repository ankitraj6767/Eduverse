export function StopTimes({pickup,dropOff,timezone}:{pickup:string|null;dropOff:string|null;timezone?:string}){
  return <dl className="academic-list">
    <div><dt>Pickup (school local)</dt><dd>{pickup?<time dateTime={pickup}>{pickup}</time>:'Not scheduled'}</dd></div>
    <div><dt>Drop-off (school local)</dt><dd>{dropOff?<time dateTime={dropOff}>{dropOff}</time>:'Not scheduled'}</dd></div>
    {timezone&&<div><dt>School time zone</dt><dd>{timezone}</dd></div>}
  </dl>;
}

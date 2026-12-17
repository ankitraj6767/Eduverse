type TripWindow={from:string;to:string};

const DAY=86_400_000;

function civilMidnight(value:string){
  if(!/^[0-9]{4}-[0-9]{2}-[0-9]{2}$/.test(value)||value.startsWith('0000-'))return null;
  const instant=Date.parse(value+'T00:00:00Z');
  return Number.isFinite(instant)&&new Date(instant).toISOString().slice(0,10)===value?instant:null;
}

function civilWindow(first:number,last:number):TripWindow|null{
  const from=new Date(first).toISOString().slice(0,10),to=new Date(last).toISOString().slice(0,10);
  return civilMidnight(from)===first&&civilMidnight(to)===last?{from,to}:null;
}

export function adjacentStaffTripWindows(from:string,to:string){
  const first=civilMidnight(from),last=civilMidnight(to);
  // Match the existing staff transport native inclusive range: at most 31 days apart.
  if(first===null||last===null||last<first||last-first>31*DAY)return {previous:null,next:null};
  const width=last-first+DAY;
  // This is civil-date arithmetic over explicit school-local dates, not a timezone inference.
  return {previous:civilWindow(first-width,last-width),next:civilWindow(first+width,last+width)};
}

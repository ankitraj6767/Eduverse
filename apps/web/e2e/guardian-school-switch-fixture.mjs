// Opt-in disposable Web fixture. All identities, tenants and data are fictional.
const names = ['Fictional Alder Guardian School', 'Fictional Birch Guardian School'];
const children = ['Fictional Alder Linked Learner', 'Fictional Birch Linked Learner'];
const schools = ['2fb157e0-5fcb-4000-8000-000000000001', '2fb157e0-5fcb-4000-8000-000000000002'];
const learners = ['2fb157e0-5fcb-4000-8000-000000000011', '2fb157e0-5fcb-4000-8000-000000000012'];
export const guardianSwitchCookie='fixture-guardian-switch=enabled';
export const guardianSwitchHealth='/health/guardian-school-switch';
export function guardianSchoolSwitchFixture() {
  const scopedChildren=[0,0], announcementChecks=[0,0];
  let unknownChildren=0;
  const readCounts=()=>({fixture:'guardian-school-switch', scopedChildren:[...scopedChildren],
    announcementChecks:[...announcementChecks], unknownChildren});
  const route=(url,method,json)=>{
    if(method!=='GET') return json(405,{});
    if(url.pathname==='/api/v1/me/schools')
      return json(200,schools.map((id,i)=>({id,slug:'fictional-guardian-switch-'+i,displayName:names[i],permissions:[]})));
    const route=url.pathname.match(/^\/api\/v1\/schools\/([^/]+)\/(.+)$/);
    if(!route) return json(404,{});
    const [,school,resource]=route;
    const index=schools.indexOf(school);
    if(index<0){
      if(resource==='my-children') unknownChildren++;
      return json(404,{});
    }
    if(resource==='my-children'){
      scopedChildren[index]++;
      const after=url.searchParams.get('after');
      return json(200,after&&after>=learners[index]?[]:[{studentId:learners[index],displayName:children[index]}]);
    }
    if(resource==='my-announcements/capabilities'){
      announcementChecks[index]++;
      return json(200,{enabled:index===0});
    }
    return json(404,{}); // No fallback to the shared fixture or grants.
  };
  return {readCounts,route};
}

// Opt-in disposable Web fixture. All identities, tenants and data are fictional.
const names = ['Fictional Alder Guardian School', 'Fictional Birch Guardian School'];
const children = ['Fictional Alder Linked Learner', 'Fictional Birch Linked Learner'];
const schools = ['2fb157e0-5fcb-4000-8000-000000000001', '2fb157e0-5fcb-4000-8000-000000000002'];
const learners = ['2fb157e0-5fcb-4000-8000-000000000011', '2fb157e0-5fcb-4000-8000-000000000012'];
const removedLearner={studentId:learners[0],displayName:'Fictional Former Alder Learner'};
const sibling={studentId:'2fb157e0-5fcb-4000-8000-000000000013',displayName:'Fictional Retained Alder Sibling'};
const refreshAnchor=/^1fb157e0-5fcb-4000-8000-[0-9a-f]{12}$/;
export const guardianSwitchCookie='fixture-guardian-switch=enabled';
export const guardianSwitchHealth='/health/guardian-school-switch';
export function guardianSchoolSwitchFixture() {
  const scopedChildren=[0,0], announcementChecks=[0,0];
  let unknownChildren=0;
  // Only a unique exact Alder cursor opts into this sequence. The fixture
  // intentionally serves one prior roster and then the current scoped roster.
  const refreshCases=new Map();
  let pendingRecognition=null;
  const readCounts=()=>({fixture:'guardian-school-switch', scopedChildren:[...scopedChildren],
    announcementChecks:[...announcementChecks], unknownChildren,
    refreshCases:Object.fromEntries(refreshCases)});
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
      if(index===0&&after&&refreshAnchor.test(after)){
        if(!refreshCases.has(after)){
          if(refreshCases.size>=12)return json(400,{});
          refreshCases.set(after,{limits:[],recognitionChecks:0});
        }
        const observed=refreshCases.get(after);
        observed.limits.push(url.searchParams.get('limit'));
        const reading=observed.limits.length;
        pendingRecognition=reading%2===1?observed:null;
        return json(200,reading===1?[removedLearner,sibling]:[sibling]);
      }
      return json(200,after&&after>=learners[index]?[]:[{studentId:learners[index],displayName:children[index]}]);
    }
    if(index===0&&resource==='my-recognition/capabilities'&&pendingRecognition){
      pendingRecognition.recognitionChecks++;
      pendingRecognition=null;
      return json(200,{canReadSelf:false,canReadLinkedChildren:true});
    }
    if(resource==='my-announcements/capabilities'){
      announcementChecks[index]++;
      return json(200,{enabled:index===0});
    }
    return json(404,{}); // No fallback to the shared fixture or grants.
  };
  return {readCounts,route};
}

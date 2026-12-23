part of 'school_directory.dart';

enum SubjectGroupMembershipOutcome {notSent,uncertain,recorded,observed}

final class SubjectGroupMembershipBasis {
  const SubjectGroupMembershipBasis._(this.group,this._lease,this.catalogue,this.current);
  final SubjectGroupDetail group;
  final AccessLease _lease;
  final List<GroupCatalogSubject> catalogue,current;
}
final class SubjectGroupMembershipProposal {
  const SubjectGroupMembershipProposal._(this.basis,this.desired);
  final SubjectGroupMembershipBasis basis;
  final List<GroupCatalogSubject> desired;
  static SubjectGroupMembershipProposal? prepare(SubjectGroupMembershipBasis basis,List<GroupCatalogSubject> desired){
    if(desired.isEmpty||desired.length>16||desired.toSet().length!=desired.length||
        !desired.every(basis.catalogue.contains)||basis.group.header.retired||
        basis.group.header.revision>=9007199254740991){
      return null;
    }
    final current=basis.current.map((s)=>s._id).toSet(),replacement=desired.map((s)=>s._id).toSet();
    if(current.length==replacement.length&&current.containsAll(replacement))return null;
    return SubjectGroupMembershipProposal._(basis,List.unmodifiable(desired));
  }
}
final class ReviewedSubjectGroupMembership {
  ReviewedSubjectGroupMembership._(this._proposal,this._epoch);
  SubjectGroupMembershipProposal? _proposal;
  final Object _epoch;
  Object? _owner;
  bool _started=false,_contradictory=false;
  bool get mayCheck=>_proposal!=null&&_owner!=null&&!_contradictory;
  bool get hasContradictoryObservation=>_contradictory;
  void forget(){_proposal=null;}
}
extension ReviewedSubjectGroupMembershipDirectory on SchoolDirectory {
  bool canReviewSubjectGroupMembership(SchoolMembership school,SubjectGroupDetail group){
    final prior=group.header;
    if(prior.retired||prior.revision>=9007199254740991||
        !canCreateSubjectGroup(school,prior._year)){
      return false;
    }
    final fence=_groupActions();
    return !fence.pending.containsKey(fence.key(prior));
  }

  Future<SubjectGroupDetail> _membershipGroup(SchoolMembership school,SubjectGroupHeader known,
      AccessLease lease,CancelToken request)async{
    final year=known._year;
    await _proveGroupCreation(school,year,lease,request);
    final raw=await _groupCreationWire(school,year,lease,request,
      '${_subjectGroupsPath(school,year)}/${known.code}','GET',200);
    final fields=_subjectGroupOrderWire(raw,detail:true);
    final header=SubjectGroupHeader._parse(year,fields,detail:true);
    if(header.code!=known.code)throw _invalid;
    final detail=_parseSubjectGroupDetail(year,header,fields);
    await _proveGroupCreation(school,year,lease,request);
    return detail;
  }

  Future<List<GroupCatalogSubject>> _membershipCatalogue(SchoolMembership school,SubjectGroupYear year,
      AccessLease lease,CancelToken request)async{
    await _proveGroupCreation(school,year,lease,request);
    final raw=await _groupCreationWire(school,year,lease,request,
      '/api/v1/schools/${school.id}/academic-years/${year._year.id}/subjects','GET',200,max:192*1024);
    final wire=_StaffCategoryWire(raw);
    final rows=wire._comparisonArray(399,()=>wire._object(3,(key)=>switch(key){
      'id'||'code'||'label'=>wire._string(),_=>throw _invalid,
    }));
    wire._end();
    final result=_groupCreationSubjects(rows);
    await _proveGroupCreation(school,year,lease,request);
    return result;
  }

  List<GroupCatalogSubject> _membershipRebase(List<GroupCatalogSubject> prior,List<GroupCatalogSubject> all){
    final rows=<GroupCatalogSubject>[];
    for(final member in prior){
      final exact=all.where((s)=>s._id==member._id&&s.code==member.code&&s.label==member.label);
      if(exact.length!=1)throw _forbidden;
      rows.add(exact.single);
    }
    return List.unmodifiable(rows);
  }

  Future<SubjectGroupMembershipBasis> openSubjectGroupMembership(SchoolMembership school,SubjectGroupDetail group,
      {required CancelToken cancel})=>_withStaffFollowupTransport(cancel,(request)async{
      if(!canReviewSubjectGroupMembership(school,group))throw _forbidden;
      final prior=group.header,year=prior._year;
      _comparisonId(school.id);_comparisonId(year._year.id);
      final lease=await _session.access();
      final fresh=await _membershipGroup(school,prior,lease,request);
      if(!_sameGroupOrderBasis(group,fresh))throw _forbidden;
      final catalogue=await _membershipCatalogue(school,year,lease,request);
      final selected=_membershipRebase(fresh.subjects,catalogue);
      if(!_sameGroupOrderBasis(fresh,await _membershipGroup(school,prior,lease,request))||
          !canReviewSubjectGroupMembership(school,fresh)){
        throw _forbidden;
      }
      return SubjectGroupMembershipBasis._(fresh,lease,catalogue,selected);
    });

  Future<void> _membershipFresh(SchoolMembership school,SubjectGroupMembershipProposal p,CancelToken request)async{
    final b=p.basis,prior=b.group.header,year=prior._year,lease=b._lease;
    if(!canReviewSubjectGroupMembership(school,b.group)||
        SubjectGroupMembershipProposal.prepare(b,p.desired)==null){
      throw _forbidden;
    }
    final first=await _membershipGroup(school,prior,lease,request);
    if(!_sameGroupOrderBasis(b.group,first))throw _forbidden;
    final catalogue=await _membershipCatalogue(school,year,lease,request);
    _membershipRebase(b.current,catalogue);_membershipRebase(p.desired,catalogue);
    if(!_sameGroupOrderBasis(first,await _membershipGroup(school,prior,lease,request))){
      throw _forbidden;
    }
    await _proveGroupCreation(school,year,lease,request);
  }

  Future<ReviewedSubjectGroupMembership> reviewSubjectGroupMembership(SchoolMembership school,
      SubjectGroupMembershipProposal proposal,{required CancelToken cancel})=>
    _withStaffFollowupTransport(cancel,(request)async{
      final fence=_groupActions(),key=fence.key(proposal.basis.group.header),epoch=fence.epoch(key);
      if(epoch==null||fence.pending.containsKey(key))throw _forbidden;
      await _membershipFresh(school,proposal,request);
      if(!identical(fence,_groupActions())||!identical(fence.epoch(key),epoch)||fence.pending.containsKey(key)){
        throw _forbidden;
      }
      return ReviewedSubjectGroupMembership._(proposal,epoch);
    });

  bool canConfirmSubjectGroupMembership(SchoolMembership school,ReviewedSubjectGroupMembership review){
    final p=review._proposal;
    if(p==null||review._started||!_session.isCurrent(p.basis._lease)||
        !canReviewSubjectGroupMembership(school,p.basis.group)){
      return false;
    }
    final fence=_groupActions(),key=fence.key(p.basis.group.header);
    return identical(fence.epoch(key),review._epoch)&&!fence.pending.containsKey(key);
  }

  bool _membershipMatches(SubjectGroupMembershipProposal p,SubjectGroupDetail detail){
    final prior=p.basis.group.header,current=detail.header;
    return identical(prior._year,current._year)&&current.code==prior.code&&current.label==prior.label&&
      !current.retired&&current.revision==prior.revision+1&&_sameGroupOrder(detail.subjects,p.desired);
  }
  Future<bool> _membershipObserved(SchoolMembership school,SubjectGroupMembershipProposal p,
      ReviewedSubjectGroupMembership review,CancelToken request)async{
    final prior=p.basis.group.header;
    final detail=await _membershipGroup(school,prior,p.basis._lease,request);
    if(!identical(review._proposal,p))throw _forbidden;
    // Only the exact current revision is observable. Once a later revision or
    // contradictory immutable next revision is seen, a lower/matching replay
    // cannot resolve uncertainty or authorize a further mutation.
    if(detail.header.revision>prior.revision+1||
        (detail.header.revision==prior.revision+1&&!_membershipMatches(p,detail))){
      review._contradictory=true;
    }
    return !review._contradictory&&_membershipMatches(p,detail);
  }

  Future<SubjectGroupMembershipOutcome> confirmSubjectGroupMembership(SchoolMembership school,
      ReviewedSubjectGroupMembership review,{required CancelToken cancel})async{
    final p=review._proposal;
    if(p==null||!canConfirmSubjectGroupMembership(school,review))return SubjectGroupMembershipOutcome.notSent;
    review._started=true;
    final prior=p.basis.group.header,year=prior._year,lease=p.basis._lease,
      fence=_groupActions(),key=fence.key(prior);
    try{
      return await _withStaffFollowupTransport(cancel,(request)async{
        await _membershipFresh(school,p,request);
        final raw=await _groupCreationWire(school,year,lease,request,
          '${_subjectGroupsPath(school,year)}/${prior.code}','PUT',200,
          data:{'expectedRevision':prior.revision,'label':prior.label,
            'subjectIds':[for(final member in p.desired)member._id]},max:2048,beforeSend:(){
            if(!identical(review._proposal,p)||!identical(fence,_groupActions()))throw _forbidden;
            final owner=fence.claim(key,review._epoch);
            if(owner==null)throw _forbidden;
            review._owner=owner;
          });
        final receipt=SubjectGroupHeader._parse(year,_subjectGroupOrderWire(raw,detail:false),detail:false);
        if(receipt.code!=prior.code||receipt.label!=prior.label||receipt.retired||
            receipt.revision!=prior.revision+1||!(await _membershipObserved(school,p,review,request))||
            !identical(review._proposal,p)||!identical(fence,_groupActions())){
          throw _invalid;
        }
        fence.finish(key,review._owner);
        return SubjectGroupMembershipOutcome.recorded;
      });
    }catch(_){return review._owner==null?SubjectGroupMembershipOutcome.notSent:SubjectGroupMembershipOutcome.uncertain;}
  }
  Future<SubjectGroupMembershipOutcome> checkSubjectGroupMembership(SchoolMembership school,
      ReviewedSubjectGroupMembership review,{required CancelToken cancel})async{
    final p=review._proposal,owner=review._owner;
    if(p==null||owner==null||review._contradictory)return SubjectGroupMembershipOutcome.uncertain;
    final fence=_groupActions(),key=fence.key(p.basis.group.header);
    if(!identical(fence.pending[key],owner))return SubjectGroupMembershipOutcome.uncertain;
    try{
      final ok=await _withStaffFollowupTransport(cancel,(request)=>_membershipObserved(school,p,review,request));
      if(!ok||!identical(review._proposal,p)||!identical(fence,_groupActions())){
        throw _invalid;
      }
      fence.finish(key,owner);
      return SubjectGroupMembershipOutcome.observed;
    }catch(_){return SubjectGroupMembershipOutcome.uncertain;}
  }
}

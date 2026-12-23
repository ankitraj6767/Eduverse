part of 'school_directory.dart';

extension StaffIssueInvoiceGrant on SchoolMembership {
  bool get canReviewStaffInvoiceIssue => permissions.contains('fees.read') &&
      permissions.contains('fees.issue');
}

final class StaffInvoiceCandidate {
  const StaffInvoiceCandidate._(this._scope,this._bearer,this._id,this._plan,
    this._student,this.reference,this._currency,this._created,this.revision,
    this._issuedAt);
  final _FeesScope _scope;
  final String _bearer,_id,_plan,_student,reference;
  final FeeCurrency _currency;
  final DateTime _created;
  final DateTime? _issuedAt;
  final int revision;
  bool get isDraft => _issuedAt == null;
}

final class StaffInvoiceIssueCursor {
  const StaffInvoiceIssueCursor._(this._scope,this._bearer,this._after);
  final _FeesScope _scope;
  final String _bearer,_after;
}

final class StaffInvoiceIssuePage {
  const StaffInvoiceIssuePage._(this.drafts,this.next);
  final List<StaffInvoiceCandidate> drafts;
  final StaffInvoiceIssueCursor? next;
}

final class StaffInvoiceIssueReview {
  StaffInvoiceIssueReview._(this._basis,this.lines,this._total);
  final StaffInvoiceCandidate _basis;
  final List<FeePlanLine> lines;
  final int _total;
  bool _used=false, _laterSeen=false, _forgotten=false;
  String get reference => _basis.reference;
  int get revision => _basis.revision;
  bool get mayCheck => _used && !_forgotten;
  String get formattedTotal => _basis._currency.formatMinor(_total);
  String formattedAmount(FeePlanLine line) => _basis._currency.formatMinor(line._amountMinor);
  void forget() { _forgotten = true; }
}

enum StaffInvoiceIssueOutcome { notSent, uncertain, recorded, observed }

final class _StaffInvoiceIssueFence {
  _StaffInvoiceIssueFence(this.generation);
  final int generation;
  final _salt = (Random.secure().nextInt(1<<30),Random.secure().nextInt(1<<30));
  final keys=<int>{};
  int key(StaffInvoiceCandidate row) => Object.hash(_salt,row._scope.$2,row._id);
  bool available(StaffInvoiceCandidate row) => keys.length<2048&&!keys.contains(key(row));
  bool claim(StaffInvoiceCandidate row) => available(row)&&keys.add(key(row));
}
final _staffInvoiceIssueFences=Expando<_StaffInvoiceIssueFence>();
const _staffInvoicePageSize=24;
const _staffInvoiceBodyLimit=32768;
final _staffInvoiceReference=RegExp(r'^FEE-[0-9A-F]{32}$');
final _staffInvoiceTextControl=RegExp(r'[\p{Cc}\p{Cs}\p{Cf}]',unicode:true);

DateTime _staffInvoiceStamp(Object? raw) =>
    _issuedInvoiceStoredInstant({'issuedAt':raw}).toUtc();

StaffInvoiceCandidate _staffInvoiceCandidate(_StaffCategoryWire wire,_FeesScope scope,String bearer) {
  final row=wire._object(10,(key)=>switch(key){
    'id'||'planId'||'studentId'||'reference'||'currency'||'state'||'createdAt'=>wire._string(),
    'revision'||'currencyMinorDigits'=>wire._revision(),
    'issuedAt'=>(value:wire._comparisonNullableString()),_=>throw _invalid,
  });
  final currency=FeeCurrency.tryParse(row['currency'],row['currencyMinorDigits']);
  final ref=row['reference'] as String, state=row['state'];
  final issue=(row['issuedAt'] as ({String? value})).value;
  final created=_staffInvoiceStamp(row['createdAt']);
  final issued=issue==null?null:_staffInvoiceStamp(issue);
  if(currency==null||_staffInvoiceReference.stringMatch(ref)!=ref||
      (state!='DRAFT'&&state!='ISSUED')||
      (state=='DRAFT')!=(issued==null)||
      (issued!=null&&issued.isBefore(created))) {
    throw _invalid;
  }
  return StaffInvoiceCandidate._(scope,bearer,_comparisonId(row['id']),
    _comparisonId(row['planId']),_comparisonId(row['studentId']),ref,currency,
    created,row['revision'] as int,issued);
}

bool _sameStaffInvoiceHeader(StaffInvoiceCandidate a,StaffInvoiceCandidate b) =>
    a._scope==b._scope&&a._bearer==b._bearer&&a._id==b._id&&a._plan==b._plan&&
    a._student==b._student&&a.reference==b.reference&&
    a._currency.code==b._currency.code&&a._currency.minorDigits==b._currency.minorDigits&&
    a._created==b._created;

bool _sameStaffInvoiceBasis(StaffInvoiceIssueReview a,StaffInvoiceIssueReview b) =>
    _sameStaffInvoiceContent(a,b)&&a._basis.revision==b._basis.revision&&
    a._basis._issuedAt==b._basis._issuedAt;

bool _sameStaffInvoiceContent(StaffInvoiceIssueReview a,StaffInvoiceIssueReview b) {
  if(!_sameStaffInvoiceHeader(a._basis,b._basis)||a._total!=b._total||
      a.lines.length!=b.lines.length) {
    return false;
  }
  for(var i=0;i<a.lines.length;i++) {
    final l=a.lines[i],r=b.lines[i];
    if(l.label!=r.label||l.dueOn!=r.dueOn||l._amountMinor!=r._amountMinor) return false;
  }
  return true;
}

bool _exactStaffIssued(StaffInvoiceIssueReview original,StaffInvoiceIssueReview actual) {
  if(actual.revision>original.revision+1) original._laterSeen=true;
  return !original._laterSeen&&_sameStaffInvoiceContent(original,actual)&&
      original._basis.isDraft&&!actual._basis.isDraft&&actual.revision==original.revision+1;
}

extension StaffInvoiceIssueDirectory on SchoolDirectory {
  _StaffInvoiceIssueFence _staffInvoiceIssueFence() {
    var fence=_staffInvoiceIssueFences[this];
    if(fence==null||fence.generation!=_session.generation) {
      fence=_StaffInvoiceIssueFence(_session.generation);
      _staffInvoiceIssueFences[this]=fence;
    }
    return fence;
  }

  Future<T> _staffInvoiceRun<T>(SchoolMembership school, CancelToken cancel,
      Future<T> Function(_StaffInvoiceReader) action) async {
    if(!school.canReviewStaffInvoiceIssue) throw _forbidden;
    final scope=_feeScope(school);
    _comparisonId(school.id);
    return _withStaffFollowupTransport(cancel,(request) async {
      final AccessLease lease;
      try { lease=await _session.access(); }
      on NoWorkspaceSession { throw _signedOut; }
      final reader=_StaffInvoiceReader(this,school,scope,cancel,request,lease);
      await reader.prove();
      final result=await action(reader);
      await reader.prove();
      await reader.live();
      return result;
    });
  }

  Future<StaffInvoiceIssuePage> staffExistingDraftInvoices(SchoolMembership school,
      {StaffInvoiceIssueCursor? after,required CancelToken cancel}) =>
    _staffInvoiceRun(school,cancel,(reader) async {
      if(after!=null&&(after._scope!=reader.scope||after._bearer!=reader.bearer)) {
        throw _forbidden;
      }
      final raw=await reader.read(reader.base,
        query:{'limit':_staffInvoicePageSize+1,'after':?after?._after});
      final wire=_StaffCategoryWire(raw);
      final rows=wire._comparisonArray(_staffInvoicePageSize+1,
        ()=>_staffInvoiceCandidate(wire,reader.scope,reader.bearer));
      wire._end();
      final references=<String>{};
      String? previous=after?._after;
      for(final row in rows) {
        final prior=previous;
        if(!references.add(row.reference)||(prior!=null&&row._id.compareTo(prior)<=0)) {
          throw _invalid;
        }
        previous=row._id;
      }
      final page=rows.take(_staffInvoicePageSize).toList();
      return StaffInvoiceIssuePage._(List.unmodifiable(page.where((r)=>r.isDraft)),
        rows.length>_staffInvoicePageSize
          ? StaffInvoiceIssueCursor._(reader.scope,reader.bearer,page.last._id):null);
    });

  bool canConfirmStaffInvoiceIssue(SchoolMembership school,StaffInvoiceIssueReview review) =>
      school.canReviewStaffInvoiceIssue&&_session.phase==SessionPhase.signedIn&&
      !_session.protectedReadsSuspended&&review._basis._scope==_feeScope(school)&&
      !review._forgotten&&!review._used&&review._basis.isDraft&&
      review.revision<9007199254740991&&_staffInvoiceIssueFence().available(review._basis);

  Future<StaffInvoiceIssueReview> reviewExistingStaffInvoice(SchoolMembership school,
      StaffInvoiceCandidate picked,{required CancelToken cancel}) =>
    _staffInvoiceRun(school,cancel,(reader) async {
      if(!picked.isDraft||picked._scope!=reader.scope||picked._bearer!=reader.bearer) {
        throw _forbidden;
      }
      final exact=await reader.detail(picked);
      if(!_sameStaffInvoiceHeader(picked,exact._basis)||
          picked.revision!=exact.revision||!exact._basis.isDraft) {
        throw _forbidden;
      }
      return exact;
    });

  Future<StaffInvoiceIssueOutcome> confirmStaffInvoiceIssue(SchoolMembership school,
      StaffInvoiceIssueReview review,{required CancelToken cancel}) async {
    if(!canConfirmStaffInvoiceIssue(school,review)) return StaffInvoiceIssueOutcome.notSent;
    var sent=false;
    try {
      final outcome = await _staffInvoiceRun(school,cancel,(reader) async {
        final basis=review._basis;
        if(basis._bearer!=reader.bearer||basis._scope!=reader.scope||
            !_sameStaffInvoiceBasis(review,await reader.detail(basis))) {
          return StaffInvoiceIssueOutcome.notSent;
        }
        await reader.prove();
        await reader.live();
        final raw=await reader.read('${reader.base}/${basis._id}/issue',
          body:{'expectedRevision':review.revision},beforeWrite:(){
            reader.current();
            if(!canConfirmStaffInvoiceIssue(school,review)||!_staffInvoiceIssueFence().claim(basis)) {
              throw _forbidden;
            }
            review._used=true;sent=true;
          });
        final returned=reader.parseDetail(raw,basis);
        if(!_exactStaffIssued(review,returned)) throw _invalid;
        final observed=await reader.detail(basis);
        if(!_exactStaffIssued(review,observed)||!_sameStaffInvoiceBasis(returned,observed)||
            review._forgotten) {
          throw _invalid;
        }
        return StaffInvoiceIssueOutcome.recorded;
      });
      return review._forgotten ? StaffInvoiceIssueOutcome.uncertain : outcome;
    } catch(_) {
      return sent?StaffInvoiceIssueOutcome.uncertain:StaffInvoiceIssueOutcome.notSent;
    }
  }

  Future<StaffInvoiceIssueOutcome> checkStaffInvoiceIssue(SchoolMembership school,
      StaffInvoiceIssueReview review,{required CancelToken cancel}) async {
    if(!review._used||review._forgotten) return StaffInvoiceIssueOutcome.uncertain;
    try {
      final outcome = await _staffInvoiceRun(school,cancel,(reader) async {
        if(reader.scope!=review._basis._scope||reader.bearer!=review._basis._bearer) {
          throw _forbidden;
        }
        final observed=await reader.detail(review._basis);
        if(review._forgotten||!_exactStaffIssued(review,observed)) throw _invalid;
        return StaffInvoiceIssueOutcome.observed;
      });
      return review._forgotten ? StaffInvoiceIssueOutcome.uncertain : outcome;
    } catch(_) {
      return StaffInvoiceIssueOutcome.uncertain;
    }
  }
}

final class _StaffInvoiceReader {
  _StaffInvoiceReader(this.directory,this.school,this.scope,this.lifetime,this.request,this.lease);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final _FeesScope scope;
  final CancelToken lifetime,request;
  final AccessLease lease;
  String get base=>'/api/v1/schools/${school.id}/fee-invoices';
  String get bearer=>sha256.convert(utf8.encode(lease.token)).toString();

  void current() {
    if(lifetime.isCancelled||request.isCancelled||!directory._session.isCurrent(lease)) throw _signedOut;
    if(!school.canReviewStaffInvoiceIssue||scope!=directory._feeScope(school)) throw _forbidden;
  }
  Future<void> live() async {
    current();
    try {
      if((await directory._session.access()).token!=lease.token) throw _signedOut;
    } on NoWorkspaceSession { throw _signedOut; }
    current();
  }
  Future<void> prove() async {
    await live();
    final members=await directory._readMemberships(cancel:request,retryUnauthorized:false,
      requireCompleteResponse:true,exactPrivateJson:true);
    await live();
    final exact=members.where((m)=>m.id==school.id);
    if(members.map((m)=>_comparisonId(m.id)).toSet().length!=members.length||exact.length!=1||
        !exact.single.canReviewStaffInvoiceIssue||exact.single.slug.value!=school.slug.value||
        exact.single.displayName!=school.displayName) {
      throw _forbidden;
    }
  }

  Future<String> read(String path,{Map<String,Object?>? query,Map<String,Object?>? body,
      void Function()? beforeWrite}) async {
    ResponseBody? remaining;
    try {
      await live();
      if(body!=null) {
        if(beforeWrite==null) throw _invalid;
        beforeWrite();
      }
      final response=await directory._dio.request<ResponseBody>(path,
        data:body,queryParameters:query,cancelToken:request,
        options:Options(method:body==null?'GET':'PUT',responseType:ResponseType.stream,
          contentType:body==null?null:Headers.jsonContentType,followRedirects:false,
          receiveDataWhenStatusError:false,validateStatus:(code)=>code==200,
          headers:{'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store'}));
      remaining=response.data;
      await live();
      final bodyData=remaining;
      final envelope=_staffInvoiceIssueEnvelope(response.headers);
      if(bodyData==null) throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(bodyData.stream,maxBytes:_staffInvoiceBodyLimit,
        ensureCurrent:current,abort:request.cancel);
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length) {
        throw _invalid;
      }
      await live();
      return raw;
    } on DioException catch(error) {
      await live();
      throw switch(error.response?.statusCode) {
        401=>_signedOut,403||404=>_forbidden,_=>_unavailable,
      };
    } on FormatException { throw _invalid; }
    finally {
      final body=remaining;
      if(body!=null) {
        await body.stream.listen((_) {}).cancel();
      }
    }
  }

  Future<StaffInvoiceIssueReview> detail(StaffInvoiceCandidate picked) async =>
      parseDetail(await read('$base/${picked._id}'),picked);

  StaffInvoiceIssueReview parseDetail(String raw,StaffInvoiceCandidate picked) {
    final wire=_StaffCategoryWire(raw);
    final row=wire._object(3,(key)=>switch(key){
      'invoice'=>_staffInvoiceCandidate(wire,scope,bearer),
      'lines'=>wire._comparisonArray(20,()=>FeePlanLine._parse(wire._object(3,(name)=>switch(name){
        'label'||'dueOn'=>wire._string(),'amountMinor'=>wire._revision(),_=>throw _invalid,
      }))),
      'totalMinor'=>wire._revision(),_=>throw _invalid,
    });
    wire._end();
    final invoice=row['invoice'] as StaffInvoiceCandidate;
    final lines=row['lines'] as List<FeePlanLine>;
    final total=row['totalMinor'] as int;
    if(!_sameStaffInvoiceHeader(picked,invoice)||total<1||total>200000000000||
        lines.isEmpty||lines.any((line)=>_staffInvoiceTextControl.hasMatch(line.label))||
        lines.fold<int>(0,(sum,line)=>sum+line._amountMinor)!=total) {
      throw _invalid;
    }
    return StaffInvoiceIssueReview._(invoice,lines,total);
  }
}

({bool identity,int? length}) _staffInvoiceIssueEnvelope(Headers headers) {
  List<String> values(String name)=>headers.map.entries
      .where((entry)=>entry.key.toLowerCase()==name).expand((entry)=>entry.value).toList();
  final lengthValues=values('content-length'),codings=values('content-encoding');
  final length=lengthValues.isEmpty?null:lengthValues.first.trim();
  final coding=codings.isEmpty?null:codings.first.trim().toLowerCase();
  if(!_feePublicationPrivateReceipt(headers)||(length!=null&&int.parse(length)>_staffInvoiceBodyLimit)) {
    throw _invalid;
  }
  return (identity:coding==null||coding=='identity',length:length==null?null:int.parse(length));
}

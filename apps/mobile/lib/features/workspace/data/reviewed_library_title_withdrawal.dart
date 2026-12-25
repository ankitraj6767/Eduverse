part of 'school_directory.dart';

// Withdraw only a known published title to its existing private DRAFT state.
// Neither archive nor any physical-copy, loan, borrower or reservation action.
enum LibraryTitleWithdrawalOutcome { notSent, uncertain, recorded, observed }

final _libraryWithdrawalFences = Expando<_ReportTemplateVersionFence>();

final class ReviewedLibraryTitleWithdrawal {
  ReviewedLibraryTitleWithdrawal._(this._directory, this._school, this._lease,
      this._lifetime, this._fence, this._claim, this._book);

  final SchoolDirectory _directory;
  SchoolMembership? _school;
  final AccessLease _lease;
  final CancelToken _lifetime;
  final _ReportTemplateVersionFence _fence;
  final int _claim;
  StaffCatalogBook? _book;
  void Function()? _unregister;
  CancelToken? _transport;
  bool _attempted = false, _busy = false, _finished = false, _contradiction = false;

  bool get _current {
    if (_lifetime.isCancelled || !_directory._session.isCurrentBearer(_lease)) {
      forget();
    }
    return _book != null;
  }

  String? get title => _current ? _book!.title : null;
  String? get author => _current ? _book!.author : null;
  String? get isbn => _current ? _book!.isbn : null;
  int? get expectedRevision => _current ? _book!._revision : null;
  bool get mayCheck => _current && _attempted && !_busy && !_finished && !_contradiction;

  void forget() {
    _unregister?.call();
    _unregister = null;
    _transport?.cancel();
    _transport = null;
    _school = null;
    _book = null;
  }
}

extension ReviewedLibraryTitleWithdrawalDirectory on SchoolDirectory {
  _ReportTemplateVersionFence _withdrawLibraryFence() {
    var fence = _libraryWithdrawalFences[this];
    if (fence == null || fence.generation != _session.generation) {
      fence = _ReportTemplateVersionFence(_session.generation);
      _libraryWithdrawalFences[this] = fence;
    }
    return fence;
  }

  bool canReviewLibraryTitleWithdrawal(SchoolMembership school, StaffCatalogBook selected) =>
      school.permissions.contains('library.manage') &&
      selected._scope == _staffCatalogScope(school) &&
      selected.state == StaffCatalogBookState.published &&
      selected._revision < _libraryTitleMaxRevision &&
      _session.phase == SessionPhase.signedIn && !_session.protectedReadsSuspended;

  bool _withdrawLibraryCurrent(SchoolMembership school, ReviewedLibraryTitleWithdrawal review) =>
      identical(review._directory, this) && identical(review._school, school) &&
      review._current && canReviewLibraryTitleWithdrawal(school, review._book!) &&
      identical(review._fence, _withdrawLibraryFence());

  Future<T> _withdrawLibraryRun<T>(CancelToken caller, Future<T> Function(CancelToken) action) =>
      _withStaffFollowupTransport(caller, (request) => action(request).timeout(
        const Duration(seconds: 15), onTimeout: () {
          if (!request.isCancelled) request.cancel();
          throw _unavailable;
        },
      ));

  Future<ReviewedLibraryTitleWithdrawal> reviewLibraryTitleWithdrawal(
      SchoolMembership school, StaffCatalogBook selected, AccessLease selectionLease,
      {required CancelToken cancel}) async {
    if (cancel.isCancelled || !_session.isCurrentBearer(selectionLease) ||
        !canReviewLibraryTitleWithdrawal(school, selected)) {
      throw _forbidden;
    }
    final fence = _withdrawLibraryFence();
    final key = Object.hash(fence.salt, school.id, selected._id, selected._revision);
    if (!fence.available(key)) throw _forbidden;
    final point = await _withdrawLibraryRun(cancel, (request) async {
      final reader = _LibraryTitleWithdrawalReader(this, school, selected._scope, selectionLease, request);
      await reader.prove();
      final title = await reader.read(selected._id);
      await reader.prove();
      return title;
    });
    if (cancel.isCancelled || !_session.isCurrentBearer(selectionLease) ||
        !canReviewLibraryTitleWithdrawal(school, selected) || !point._sameRecord(selected) ||
        !identical(fence, _withdrawLibraryFence()) || !fence.available(key)) {
      throw _forbidden;
    }
    final review = ReviewedLibraryTitleWithdrawal._(this, school, selectionLease, cancel, fence, key, point);
    try {
      review._unregister = _session.registerAccessCleanup(selectionLease, review.forget);
      if (!canConfirmLibraryTitleWithdrawal(school, review)) {
        review.forget();
        throw _forbidden;
      }
      return review;
    } on NoWorkspaceSession {
      review.forget();
      throw _signedOut;
    }
  }

  bool canConfirmLibraryTitleWithdrawal(SchoolMembership school, ReviewedLibraryTitleWithdrawal review) =>
      !review._attempted && !review._busy && !review._finished && !review._contradiction &&
      _withdrawLibraryCurrent(school, review) && review._fence.available(review._claim);

  Future<LibraryTitleWithdrawalOutcome> confirmLibraryTitleWithdrawal(
      SchoolMembership school, ReviewedLibraryTitleWithdrawal review,
      {required bool confirmed, required CancelToken cancel}) async {
    final book = review._book;
    if (!confirmed || book == null || cancel.isCancelled || !canConfirmLibraryTitleWithdrawal(school, review)) {
      return LibraryTitleWithdrawalOutcome.notSent;
    }
    review._busy = true;
    try {
      await _withdrawLibraryRun(cancel, (request) async {
        review._transport = request;
        final reader = _LibraryTitleWithdrawalReader(this, school, book._scope, review._lease, request);
        void current() {
          reader.current();
          if (!_withdrawLibraryCurrent(school, review) || !identical(book, review._book)) {
            throw _forbidden;
          }
        }
        await reader.prove();
        final prior = await reader.read(book._id);
        await reader.prove();
        current();
        if (!prior._sameRecord(book)) throw _forbidden;
        final receipt = await reader.read(book._id, revision: book._revision, beforeSend: () {
          current();
          if (review._attempted || !review._fence.claim(review._claim)) throw _forbidden;
          review._attempted = true;
        });
        current();
        if (!_matchesLibraryWithdrawal(book, receipt)) {
          review._contradiction = true;
          throw _invalid;
        }
        await _observeLibraryWithdrawal(reader, review, book);
        current();
      });
      if (cancel.isCancelled || !_withdrawLibraryCurrent(school, review) || review._contradiction) {
        return LibraryTitleWithdrawalOutcome.uncertain;
      }
      review._finished = true;
      return LibraryTitleWithdrawalOutcome.recorded;
    } catch (_) {
      return review._attempted ? LibraryTitleWithdrawalOutcome.uncertain : LibraryTitleWithdrawalOutcome.notSent;
    } finally {
      review._transport = null;
      review._busy = false;
    }
  }

  Future<void> _observeLibraryWithdrawal(_LibraryTitleWithdrawalReader reader,
      ReviewedLibraryTitleWithdrawal review, StaffCatalogBook before) async {
    if (review._contradiction || !_withdrawLibraryCurrent(reader.school, review)) throw _forbidden;
    await reader.prove();
    final point = await reader.read(before._id);
    await reader.prove();
    reader.current();
    if (!_withdrawLibraryCurrent(reader.school, review) || !identical(before, review._book)) {
      throw _forbidden;
    }
    if (!_matchesLibraryWithdrawal(before, point)) {
      // Any other state, metadata or revision cannot become proof after
      // a subsequent stale/regressing response. Exact unchanged state is
      // uncertainty, not proof that the operation was not recorded.
      if (!point._sameRecord(before)) {
        review._contradiction = true;
      }
      throw _invalid;
    }
  }

  Future<LibraryTitleWithdrawalOutcome> checkLibraryTitleWithdrawal(
      SchoolMembership school, ReviewedLibraryTitleWithdrawal review,
      {required CancelToken cancel}) async {
    final before = review._book;
    if (before == null || cancel.isCancelled || !review.mayCheck ||
        !_withdrawLibraryCurrent(school, review)) {
      return LibraryTitleWithdrawalOutcome.uncertain;
    }
    review._busy = true;
    try {
      await _withdrawLibraryRun(cancel, (request) async {
        review._transport = request;
        final reader = _LibraryTitleWithdrawalReader(this, school, before._scope, review._lease, request);
        await _observeLibraryWithdrawal(reader, review, before);
      });
      if (cancel.isCancelled || !_withdrawLibraryCurrent(school, review) || review._contradiction) {
        return LibraryTitleWithdrawalOutcome.uncertain;
      }
      review._finished = true;
      // Exact historical state observed, not evidence of which request
      // changed it. The one-attempt revision fence remains claimed.
      return LibraryTitleWithdrawalOutcome.observed;
    } catch (_) {
      return LibraryTitleWithdrawalOutcome.uncertain;
    } finally {
      review._transport = null;
      review._busy = false;
    }
  }
}

bool _matchesLibraryWithdrawal(StaffCatalogBook before, StaffCatalogBook after) =>
    before._scope == after._scope && before._id == after._id &&
    before.title == after.title && before.author == after.author && before.isbn == after.isbn &&
    before.state == StaffCatalogBookState.published && after.state == StaffCatalogBookState.draft &&
    after._revision == before._revision + 1;

final class _LibraryTitleWithdrawalReader {
  _LibraryTitleWithdrawalReader(this.directory, this.school, this.scope, this.lease, this.request);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final _StaffCatalogScope scope;
  final AccessLease lease;
  final CancelToken request;

  void current() {
    directory._assertStaffCatalogScope(school, scope, request);
    if (!directory._session.isCurrentBearer(lease)) throw _signedOut;
    if (!school.permissions.contains('library.manage')) throw _forbidden;
    _comparisonId(school.id);
  }

  Future<void> prove() async {
    current();
    final members = await directory._readMemberships(cancel: request,
        retryUnauthorized: false, requireCompleteResponse: true, exactPrivateJson: true);
    current();
    final exact = members.where((member) => member.id == school.id);
    if (members.map((member) => _comparisonId(member.id)).toSet().length != members.length ||
        exact.length != 1 || exact.single.slug.value != school.slug.value ||
        exact.single.displayName != school.displayName ||
        !exact.single.permissions.contains('library.manage')) {
      throw _forbidden;
    }
  }

  Future<StaffCatalogBook> read(String id, {int? revision, void Function()? beforeSend}) async {
    ResponseBody? remaining;
    try {
      current();
      final path = '${directory._staffBooksPath(school)}/${_comparisonId(id)}';
      if (revision != null) {
        if (beforeSend == null || revision < 0 || revision >= _libraryTitleMaxRevision) {
          throw _forbidden;
        }
        beforeSend();
      }
      final reply = await directory._dio.request<ResponseBody>(
        revision == null ? path : '$path/state',
        data: revision == null ? null : {'state': 'DRAFT', 'expectedRevision': revision},
        cancelToken: request,
        options: Options(
          method: revision == null ? 'GET' : 'PUT',
          responseType: ResponseType.stream,
          followRedirects: false,
          receiveDataWhenStatusError: false,
          validateStatus: (code) => code == 200,
          contentType: revision == null ? null : Headers.jsonContentType,
          headers: {'Authorization': 'Bearer ${lease.token}', 'Accept': 'application/json', 'Cache-Control': 'no-store'},
        ),
      );
      remaining = reply.data;
      current();
      final body = remaining, envelope = _libraryTitleEnvelope(reply.headers);
      if (body == null || reply.statusCode != 200) throw _invalid;
      remaining = null;
      final raw = await readBoundedUtf8Body(body.stream, maxBytes: _libraryTitleWireLimit,
        ensureCurrent: current, abort: request.cancel);
      if (envelope.identity && envelope.length != null &&
          utf8.encode(raw).length != envelope.length) {
        throw _invalid;
      }
      current();
      return _parseLibraryTitlePublication(raw, scope);
    } on DioException catch (error) {
      current();
      throw switch (error.response?.statusCode) {
        401 => _signedOut, 403 || 404 => _forbidden, _ => _unavailable,
      };
    } on FormatException {
      throw _invalid;
    } finally {
      final body = remaining;
      if (body != null) {
        if (!request.isCancelled) request.cancel();
        unawaited(_discardLibraryWithdrawalBody(body));
      }
    }
  }
}

Future<void> _discardLibraryWithdrawalBody(ResponseBody body) async {
  try {
    await body.stream.listen((_) {}).cancel();
  } catch (_) {
    // The private response was rejected and the request already aborted.
  }
}

enum LibraryDraftReplacementOutcome { notSent, uncertain, recorded, observed }

LibraryTitleCreationText? reviewLibraryDraftReplacementText(String title,String author,String isbn,
    {required bool explicitNullIsbn}) {
  if (explicitNullIsbn && isbn.isNotEmpty || !explicitNullIsbn && isbn.trim().isEmpty) return null;
  final text = reviewLibraryTitleCreationText(title,author,isbn);
  if (text == null || (text.isbn == null) != explicitNullIsbn) return null;
  return text;
}

LibraryTitleCreationText _replacementTitle(StaffCatalogBook book) =>
    (title:book.title,author:book.author,isbn:book.isbn);
LibraryTitleCreationText _readReplacementTitle(_StaffCategoryWire wire) {
  Object nullable() {
    wire._space();
    if (wire._wire.startsWith('null',wire._at)) {
      wire._at+=4;return _LibraryTitleNull.value;
    }
    return wire._string();
  }
  final fields=wire._object(3,(key)=>switch(key){
    'title'=>wire._string(),'author'||'isbn'=>nullable(),_=>throw _invalid,
  });
  final title=fields['title'] as String;
  final author=fields['author']==_LibraryTitleNull.value?null:fields['author'] as String;
  final isbn=fields['isbn']==_LibraryTitleNull.value?null:fields['isbn'] as String;
  final canonical=reviewLibraryDraftReplacementText(title,author??'',isbn??'',explicitNullIsbn:isbn==null);
  if(canonical==null||canonical!=(title:title,author:author,isbn:isbn)) throw _invalid;
  return canonical;
}

final _libraryDraftReplacementFences=Expando<_ReportTemplateVersionFence>();

final class ReviewedLibraryDraftReplacement {
  ReviewedLibraryDraftReplacement._(this._directory,this._school,this._lease,this._book,
    this._target,this._fence,this._claim);
  final SchoolDirectory _directory;
  SchoolMembership? _school;
  AccessLease? _lease;
  StaffCatalogBook? _book;
  LibraryTitleCreationText? _target;
  String? _replacementId;
  final _ReportTemplateVersionFence _fence;
  final int _claim;
  void Function()? _unregister,_detachLifetime;
  CancelToken? _operation;
  bool _attempted=false,_busy=false,_finished=false,_contradiction=false;
  bool get _current {
    final lease=_lease;
    if(lease==null||!_directory._session.isCurrentBearer(lease)) forget();
    return _book!=null&&_target!=null;
  }
  String? get originalTitle=>_current?_book?.title:null;
  String? get originalAuthor=>_current?_book?.author:null;
  String? get originalIsbn=>_current?_book?.isbn:null;
  String? get title=>_current?_target?.title:null;
  String? get author=>_current?_target?.author:null;
  String? get isbn=>_current?_target?.isbn:null;
  bool get mayCheck=>_current&&_replacementId!=null&&_attempted&&!_busy&&!_finished&&!_contradiction;
  void forget(){
    _detachLifetime?.call();_detachLifetime=null;
    _unregister?.call();_unregister=null;
    _school=null;_lease=null;_book=null;_target=null;_replacementId=null;
    final operation=_operation;_operation=null;
    if(operation!=null&&!operation.isCancelled) operation.cancel();
  }
  Future<T> _run<T>(CancelToken caller,Future<T> Function(CancelToken) use)async{
    if(!_current||caller.isCancelled||_operation!=null)throw _forbidden;
    final operation=_operation=CancelToken();
    CancelToken? forward=operation;
    unawaited(caller.whenCancel.then<void>((_)=>forward?.cancel()));
    try{
      return await Future.any<T>([
        use(operation),operation.whenCancel.then<T>((_)=>throw _signedOut),
      ]).timeout(const Duration(seconds:30),onTimeout:(){
        if(!operation.isCancelled)operation.cancel();
        throw _unavailable;
      });
    }finally{
      forward=null;
      if(identical(_operation,operation))_operation=null;
    }
  }
}

final class _LibraryDraftReplacementReader {
  _LibraryDraftReplacementReader(this.directory,this.school,this.book,this.lease,this.operation);
  final SchoolDirectory directory;
  final SchoolMembership school;
  final StaffCatalogBook book;
  final AccessLease lease;
  final CancelToken operation;
  String get root=>'${directory._staffBooksPath(school)}/${_comparisonId(book._id)}';
  void current(){
    directory._assertStaffCatalogScope(school,book._scope,operation);
    if(!directory._session.isCurrentBearer(lease))throw _signedOut;
    if(!school.permissions.contains('library.manage'))throw _forbidden;
  }
  Future<String> read(String path,{Map<String,Object?>? data,int max=8192,void Function()? send})async{
    current();
    ResponseBody? remaining;
    try{
      if(data!=null){
        if(send==null)throw _forbidden;
        send();
      }
      final status=data==null?200:201;
      final reply=await directory._dio.request<ResponseBody>(path,data:data,cancelToken:operation,
        options:Options(method:data==null?'GET':'POST',contentType:data==null?null:Headers.jsonContentType,
          responseType:ResponseType.stream,followRedirects:false,receiveDataWhenStatusError:false,
          validateStatus:(code)=>code==status,headers:{
            'Authorization':'Bearer ${lease.token}','Accept':'application/json','Cache-Control':'no-store',
          }));
      remaining=reply.data;current();
      final body=remaining,envelope=_classCreationEnvelope(reply.headers,max);
      if(body==null||reply.statusCode!=status)throw _invalid;
      remaining=null;
      final raw=await readBoundedUtf8Body(body.stream,maxBytes:max,ensureCurrent:current,
        abort:operation.cancel,cancellation:operation.whenCancel);
      current();
      if(envelope.identity&&envelope.length!=null&&utf8.encode(raw).length!=envelope.length)throw _invalid;
      return raw;
    }on DioException catch(error){
      current();
      throw switch(error.response?.statusCode){401=>_signedOut,403||404=>_forbidden,_=>_unavailable};
    }on FormatException{throw _invalid;}
    finally{
      if(remaining case final body?){
        if(!operation.isCancelled)operation.cancel();
        unawaited(_discardReplacementBody(body));
      }
    }
  }
  Future<void> prove()async{
    final raw=await read('/api/v1/me/schools',max:1024*1024);
    final wire=_StaffCategoryWire(raw),members=<SchoolMembership>[];
    wire._require(0x5b);
    if(!wire._take(0x5d)){
      do{
        if(members.length>=400)throw _invalid;
        final fields=wire._object(4,(key)=>switch(key){
          'id'||'slug'||'displayName'=>wire._string(),
          'permissions'=>(() {
            final permissions=<String>{};
            wire._require(0x5b);
            if(!wire._take(0x5d)){
              do{
                if(permissions.length>=512||!permissions.add(wire._string()))throw _invalid;
              }while(wire._take(0x2c));
              wire._require(0x5d);
            }
            return permissions.toList();
          })(),_=>throw _invalid,
        });
        members.add(SchoolMembership.fromJson(fields));
      }while(wire._take(0x2c));
      wire._require(0x5d);
    }
    wire._end();
    final exact=members.where((member)=>member.id==school.id);
    if(members.map((member)=>_comparisonId(member.id)).toSet().length!=members.length||
        exact.length!=1||exact.single.slug.value!=school.slug.value||
        exact.single.displayName!=school.displayName||!exact.single.permissions.contains('library.manage')){
      throw _forbidden;
    }
    current();
  }
  Future<void> eligibility()async{
    await prove();
    final wire=_StaffCategoryWire(await read('$root/draft-replacement-review'));
    final fields=wire._object(4,(key)=>switch(key){
      'schoolId'||'originalId'=>wire._string(),'revision'=>wire._revision(),
      'original'=>_readReplacementTitle(wire),_=>throw _invalid,
    });wire._end();
    if(fields['schoolId']!=school.id||fields['originalId']!=book._id||fields['revision']!=0||
        fields['original']!=_replacementTitle(book)){
      throw _invalid;
    }
    await prove();current();
  }
  Future<void> observe(ReviewedLibraryDraftReplacement review)async{
    final id=review._replacementId,target=review._target;
    if(id==null||target==null||review._contradiction)throw _forbidden;
    await prove();
    final original=_parseLibraryTitlePublication(await read(root),book._scope);
    final replacement=_parseLibraryTitlePublication(await read('${directory._staffBooksPath(school)}/$id'),book._scope);
    await prove();current();
    if(!review._current||review._replacementId!=id)throw _signedOut;
    if(original._id!=book._id||original.state!=StaffCatalogBookState.archived||original._revision!=1||
        _replacementTitle(original)!=_replacementTitle(book)||replacement._id!=id||
        replacement.state!=StaffCatalogBookState.draft||replacement._revision!=0||_replacementTitle(replacement)!=target){
      review._contradiction=true;throw _invalid;
    }
  }
}

Future<void> _discardReplacementBody(ResponseBody body)async{
  try{await body.stream.listen((_) {},onError:(Object _){}).cancel();}
  catch(_){/* The owned request is already aborted. */}
}

extension ReviewedLibraryDraftReplacementDirectory on SchoolDirectory{
  bool canReviewLibraryDraftReplacement(SchoolMembership school,StaffCatalogBook selected)=>
    school.permissions.contains('library.manage')&&selected._scope==_staffCatalogScope(school)&&
    selected.state==StaffCatalogBookState.draft&&selected._revision==0&&
    _session.phase==SessionPhase.signedIn&&!_session.protectedReadsSuspended;
  _ReportTemplateVersionFence _replacementFence(){
    var fence=_libraryDraftReplacementFences[this];
    if(fence==null||fence.generation!=_session.generation){
      fence=_ReportTemplateVersionFence(_session.generation);_libraryDraftReplacementFences[this]=fence;
    }
    return fence;
  }
  bool _replacementCurrent(SchoolMembership school,ReviewedLibraryDraftReplacement review)=>
    identical(review._directory,this)&&identical(review._school,school)&&review._current&&
    canReviewLibraryDraftReplacement(school,review._book!)&&identical(review._fence,_replacementFence());
  Future<void> verifyLibraryDraftReplacementAccess(SchoolMembership school,StaffCatalogBook book,
      AccessLease lease,{required CancelToken cancel})async{
    if(cancel.isCancelled||!_session.isCurrentBearer(lease)||!canReviewLibraryDraftReplacement(school,book))throw _forbidden;
    final operation=CancelToken();
    CancelToken? forward=operation;
    void Function()? unregister;
    try{
      unregister=_session.registerAccessCleanup(lease,operation.cancel);
      unawaited(cancel.whenCancel.then<void>((_)=>forward?.cancel()));
      await Future.any<void>([
        _LibraryDraftReplacementReader(this,school,book,lease,operation).eligibility(),
        operation.whenCancel.then<void>((_)=>throw _signedOut),
      ]).timeout(const Duration(seconds:15),onTimeout:(){
        if(!operation.isCancelled)operation.cancel();throw _unavailable;
      });
    }on NoWorkspaceSession{throw _signedOut;}
    finally{
      forward=null;unregister?.call();
      if(!operation.isCancelled)operation.cancel();
    }
    if(cancel.isCancelled||!_session.isCurrentBearer(lease)||!canReviewLibraryDraftReplacement(school,book))throw _forbidden;
  }
  Future<ReviewedLibraryDraftReplacement> reviewLibraryDraftReplacement(SchoolMembership school,
      StaffCatalogBook book,AccessLease lease,String title,String author,String isbn,
      {required bool explicitNullIsbn,required CancelToken cancel})async{
    final target=reviewLibraryDraftReplacementText(title,author,isbn,explicitNullIsbn:explicitNullIsbn);
    if(target==null||target==_replacementTitle(book)||(target.isbn!=null&&target.isbn==book.isbn))throw _forbidden;
    final fence=_replacementFence();
    final claim=Object.hash(fence.salt,school.id,book._id,book._revision);
    if(!fence.available(claim))throw _forbidden;
    await verifyLibraryDraftReplacementAccess(school,book,lease,cancel:cancel);
    if(!identical(fence,_replacementFence())||!fence.available(claim))throw _forbidden;
    final review=ReviewedLibraryDraftReplacement._(this,school,lease,book,target,fence,claim);
    try{
      review._unregister=_session.registerAccessCleanup(lease,review.forget);
      ReviewedLibraryDraftReplacement? lifetime=review;
      review._detachLifetime=()=>lifetime=null;
      unawaited(cancel.whenCancel.then<void>((_)=>lifetime?.forget()));
      if(cancel.isCancelled||!canConfirmLibraryDraftReplacement(school,review)){
        review.forget();throw _forbidden;
      }
      return review;
    }on NoWorkspaceSession{review.forget();throw _signedOut;}
  }
  bool canConfirmLibraryDraftReplacement(SchoolMembership school,ReviewedLibraryDraftReplacement review)=>
    _replacementCurrent(school,review)&&!review._attempted&&!review._busy&&!review._finished&&
    !review._contradiction&&review._fence.available(review._claim);
  Future<LibraryDraftReplacementOutcome> confirmLibraryDraftReplacement(SchoolMembership school,
      ReviewedLibraryDraftReplacement review,{required bool confirmed,required CancelToken cancel})async{
    final book=review._book,lease=review._lease,target=review._target;
    if(!confirmed||cancel.isCancelled||book==null||lease==null||target==null||
        !canConfirmLibraryDraftReplacement(school,review)){
      return LibraryDraftReplacementOutcome.notSent;
    }
    review._busy=true;
    try{
      await review._run(cancel,(operation)async{
        final reader=_LibraryDraftReplacementReader(this,school,book,lease,operation);
        void current(){
          reader.current();
          if(!_replacementCurrent(school,review))throw _forbidden;
        }
        await reader.eligibility();current();
        final raw=await reader.read('${reader.root}/reviewed-draft-replacement',data:{
          'expectedRevision':0,'expectedTitle':book.title,'expectedAuthor':book.author,'expectedIsbn':book.isbn,
          'title':target.title,'author':target.author,'isbn':target.isbn,
        },send:(){
          current();
          if(review._attempted||!review._fence.claim(review._claim))throw _forbidden;
          review._attempted=true;
        });
        current();
        final wire=_StaffCategoryWire(raw);
        final fields=wire._object(7,(key)=>switch(key){
          'schoolId'||'originalId'||'replacementId'=>wire._string(),
          'originalRevision'||'replacementRevision'=>wire._revision(),
          'original'||'replacement'=>_readReplacementTitle(wire),_=>throw _invalid,
        });wire._end();
        final id=_comparisonId(fields['replacementId']);
        if(fields['schoolId']!=school.id||fields['originalId']!=book._id||id==book._id||!_libraryCopyCreatedUuid(id)||
            fields['originalRevision']!=1||fields['replacementRevision']!=0||
            fields['original']!=_replacementTitle(book)||fields['replacement']!=target){
          review._contradiction=true;throw _invalid;
        }
        // Pin the authenticated exact receipt before a later proof can fail.
        review._replacementId=id;
        await reader.observe(review);current();
      });
      if(cancel.isCancelled||!_replacementCurrent(school,review)||review._contradiction){
        return LibraryDraftReplacementOutcome.uncertain;
      }
      review._finished=true;return LibraryDraftReplacementOutcome.recorded;
    }catch(_){return review._attempted?LibraryDraftReplacementOutcome.uncertain:LibraryDraftReplacementOutcome.notSent;}
    finally{review._busy=false;}
  }
  Future<LibraryDraftReplacementOutcome> checkLibraryDraftReplacement(SchoolMembership school,
      ReviewedLibraryDraftReplacement review,{required CancelToken cancel})async{
    final book=review._book,lease=review._lease;
    if(book==null||lease==null||cancel.isCancelled||!review.mayCheck||!_replacementCurrent(school,review)){
      return LibraryDraftReplacementOutcome.uncertain;
    }
    review._busy=true;
    try{
      await review._run(cancel,(operation)=>_LibraryDraftReplacementReader(this,school,book,lease,operation).observe(review));
      if(cancel.isCancelled||!_replacementCurrent(school,review)||review._contradiction)return LibraryDraftReplacementOutcome.uncertain;
      review._finished=true;return LibraryDraftReplacementOutcome.observed;
    }catch(_){return LibraryDraftReplacementOutcome.uncertain;}
    finally{review._busy=false;}
  }
}

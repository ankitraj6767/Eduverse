part of 'workspace_screen.dart';

enum _LeaveScreen {
  home,
  categories,
  form,
  reviewSubmit,
  recordedObservation,
  requests,
  knownReference,
  detail,
  reviewWithdraw,
}

class _StaffLeaveView extends StatefulWidget {
  const _StaffLeaveView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffLeaveView> createState() => _StaffLeaveViewState();
}

class _StaffLeaveViewState extends State<_StaffLeaveView> {
  final _start = TextEditingController();
  final _end = TextEditingController();
  StaffLeaveAccess? _access;
  StaffLeaveCategory? _category;
  ReviewedStaffLeave? _review;
  OwnStaffLeave? _request;
  _LeaveScreen _stage = _LeaveScreen.home;
  StaffLeaveWriteIssue? _error;
  CancelToken? _pending;
  bool _invalid = false;
  StaffLeaveRecordedObservation? _observation;
  Timer? _observationExpiry;
  bool _observedAttempt=false;
  String? _confirmed;

  void _clearDraft() {
    _start.clear();
    _end.clear();
    _invalid = false;
    _category = null;
    _review = null;
  }

  void _closeObservation(){
    final owner=_observation;
    _observation=null;
    _observationExpiry?.cancel();_observationExpiry=null;
    _observedAttempt=false;owner?.forget();
  }
  void _retireObservation(){
    if(!mounted||_observation==null)return;
    setState((){
      _pending?.cancel();_pending=null;_closeObservation();_clearDraft();
      _request=null;_confirmed=null;_error=null;
      _stage=_LeaveScreen.recordedObservation;
    });
  }
  @override
  void dispose() {
    _closeObservation();
    _pending?.cancel();
    _start.dispose();
    _end.dispose();
    _review = null;
    _category = null;
    _request = null;
    super.dispose();
  }

  bool _back() {
    if(_stage==_LeaveScreen.recordedObservation){
      setState((){_pending?.cancel();_pending=null;_closeObservation();_clearDraft();_error=null;_access=null;_stage=_LeaveScreen.home;});
      return true;
    }
    if (_stage == _LeaveScreen.home && _error == null) return false;
    if (_pending != null) {
      _pending?.cancel();
      if(_stage==_LeaveScreen.reviewSubmit&&_observation?.current==true){
        // Keep this exact owner until its cancelled dispatch resolves unknown.
        return true;
      }
      setState(() {
        _pending = null;
        _error = _stage==_LeaveScreen.reviewSubmit?StaffLeaveWriteIssue.notSent:StaffLeaveWriteIssue.unconfirmed;
      });
      return true;
    }
    if (_error != null) {
      _recheckAfterWrite();
      return true;
    }
    setState(() {
      switch (_stage) {
        case _LeaveScreen.home:
          break;
        case _LeaveScreen.categories:
        case _LeaveScreen.requests:
        case _LeaveScreen.knownReference:
          _clearDraft();
          _request = null;
          _confirmed = null;
          _access = null;
          _stage = _LeaveScreen.home;
        case _LeaveScreen.form:
          _clearDraft();
          _stage = _LeaveScreen.categories;
        case _LeaveScreen.reviewSubmit:
          _review = null;
          _stage = _LeaveScreen.form;
        case _LeaveScreen.recordedObservation:
          break;
        case _LeaveScreen.detail:
          _request = null;
          _confirmed = null;
          _stage = _LeaveScreen.requests;
        case _LeaveScreen.reviewWithdraw:
          _stage = _LeaveScreen.detail;
      }
    });
    return true;
  }

  void _reviewRequest() {
    final category = _category;
    final access = _access;
    if (category == null || access == null) return;
    final review = ReviewedStaffLeave.review(
      access,
      category,
      _start.text,
      _end.text,
    );
    if (review == null) {
      setState(() => _invalid = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _review = review;
      _invalid = false;
      _stage = _LeaveScreen.reviewSubmit;
    });
  }

  void _recheckAfterWrite() {
    final issue = _error;
    setState(() {
      _error = null;
      _confirmed = null;
      if (issue == StaffLeaveWriteIssue.denied ||
          issue == StaffLeaveWriteIssue.signedOut) {
        _request = null;
        _access = null;
        _stage = _LeaveScreen.home;
      } else if (_stage == _LeaveScreen.reviewSubmit) {
        if(issue==StaffLeaveWriteIssue.unconfirmed){
          _clearDraft();
          _stage=_LeaveScreen.recordedObservation;
        }else{
          _closeObservation();_clearDraft();
          _stage = _LeaveScreen.requests;
        }
      } else {
        _stage = _request == null ? _LeaveScreen.requests : _LeaveScreen.detail;
      }
    });
  }

  Future<void> _send() async {
    final access = _access;
    final review = _review;
    final selected = _request;
    final opening = _stage == _LeaveScreen.reviewSubmit;
    if (_pending != null ||
        _error != null ||
        access == null ||
        (opening
            ? review == null
            : _stage != _LeaveScreen.reviewWithdraw || selected == null)) {
      return;
    }
    final runtime = widget.runtime;
    final session = runtime.session;
    final token = CancelToken();
    final epoch = session.protectedReadEpoch;
    final account = session.generation;
    setState(() {
      _pending = token;
      _confirmed = null;
      _start.clear();
      _end.clear();
    });
    bool owns() =>
        mounted &&
        identical(token, _pending) &&
        session.generation == account &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;
    bool current()=>owns()&&!token.isCancelled;
    try {
      final saved = opening
          ? await runtime.directory.submitReviewedStaffLeave(
              widget.school,
              access,
              review!,
              cancel: token,
              onDispatched:(owner){
                if(!current()){owner.forget();throw StateError('Leave review scope closed');}
                _closeObservation();
                _observation=owner;
                _observationExpiry=Timer.periodic(const Duration(milliseconds:250),(_){
                  if(!owner.current){owner.forget();_retireObservation();}
                });
              },
              onObservationRetired:_retireObservation,
            )
          : await runtime.directory.withdrawReviewedStaffLeave(
              widget.school,
              access,
              selected!,
              cancel: token,
            );
      if (!current()) return;
      setState(() {
        _pending = null;
        _closeObservation();
        _clearDraft();
        _request = saved;
        _confirmed = opening
            ? 'The school confirmed your leave request.'
            : 'The school confirmed the withdrawal.';
        _stage = _LeaveScreen.detail;
      });
    } on StaffLeaveWriteFailure catch (failure) {
      if (!owns()) return;
      _failed(failure.issue);
    } catch (_) {
      if (!owns()) return;
      _failed(StaffLeaveWriteIssue.unconfirmed);
    }
  }

  void _failed(StaffLeaveWriteIssue issue) {
    setState(() {
      _pending = null;
      _error = issue;
      if(issue==StaffLeaveWriteIssue.unconfirmed&&_stage==_LeaveScreen.reviewSubmit){
        _clearDraft();
      }else if(_stage==_LeaveScreen.reviewSubmit){
        _closeObservation();
      }
      if (issue == StaffLeaveWriteIssue.denied ||
          issue == StaffLeaveWriteIssue.signedOut ||
          issue == StaffLeaveWriteIssue.stale) {
        _clearDraft();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_pending != null) return const _Busy();
    if (_error case final issue?) return _failure(issue);
    final access = _access;
    if (access == null || _stage == _LeaveScreen.home) return _entry();
    return switch (_stage) {
      _LeaveScreen.home => _entry(),
      _LeaveScreen.categories => _categories(access),
      _LeaveScreen.form => _form(),
      _LeaveScreen.reviewSubmit => _reviewSubmit(),
      _LeaveScreen.recordedObservation => _recordedObservation(),
      _LeaveScreen.requests => _requests(access),
      _LeaveScreen.knownReference => _knownReference(access),
      _LeaveScreen.detail => _detail(access, _request!),
      _LeaveScreen.reviewWithdraw => _reviewWithdraw(_request!),
    };
  }

  Widget _entry() {
    final runtime = widget.runtime;
    return _WorkspacePager<StaffLeaveAccess, Never>(
      load: (_, cancel) =>
          runtime.directory.staffLeaveAccess(widget.school, cancel: cancel),
      signOut: runtime.session.signOut,
      errorTitle: 'Staff leave access could not be verified',
      content: (access, _, _, _) => _List(
        count: 4,
        item: (_, index) => switch (index) {
          0 => _Heading('Staff leave', widget.school.displayName),
          1 => Card(
            child: ListTile(
              title: const Text('My leave requests'),
              subtitle: const Text('Check your own private requests.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _access = access;
                _stage = _LeaveScreen.requests;
              }),
            ),
          ),
          2 => Card(
            child: ListTile(
              title: const Text('Request staff leave'),
              subtitle: const Text(
                'Choose a category and school calendar dates.',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _access = access;
                _stage = _LeaveScreen.categories;
              }),
            ),
          ),
          _ => Card(
            child: ListTile(
              title: const Text('Check a leave request reference'),
              subtitle: const Text('Look up one of your own requests only.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _access = access;
                _stage = _LeaveScreen.knownReference;
              }),
            ),
          ),
        },
      ),
    );
  }

  Widget _knownReference(StaffLeaveAccess access) {
    final runtime = widget.runtime;
    final session = runtime.session;
    return ListenableBuilder(
      listenable: session,
      builder: (_, _) => session.protectedReadsSuspended
          ? const _Busy()
          : _StaffLeaveReferenceView(
              key: ValueKey((
                widget.school.id,
                session.generation,
                session.protectedReadEpoch,
              )),
              school: widget.school,
              runtime: runtime,
              access: access,
            ),
    );
  }

  Widget _categories(StaffLeaveAccess access) {
    final runtime = widget.runtime;
    return _WorkspacePager<
      StaffLeavePage<StaffLeaveCategory>,
      StaffLeaveCursor
    >(
      load: (after, cancel) => runtime.directory.staffLeaveCategories(
        widget.school,
        access,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Leave categories could not be loaded',
      content: (data, page, first, next) => _List(
        count: data.rows.length + 3,
        item: (_, index) {
          if (index == 0) {
            return _Heading(
              'Choose a leave category',
              widget.school.displayName,
            );
          }
          if (index == 1) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh leave categories',
            );
          }
          if (index == data.rows.length + 2) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.rows.isEmpty
                  ? 'No leave categories are available on this page.'
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final category = data.rows[index - 2];
          return Card(
            child: ListTile(
              title: Text(category.label),
              subtitle: Text('Category code: ${category.code}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _category = category;
                _stage = _LeaveScreen.form;
              }),
            ),
          );
        },
      ),
    );
  }

  Widget _dateField(
    TextEditingController controller,
    String label, {
    bool last = false,
  }) => TextField(
    controller: controller,
    maxLength: 10,
    decoration: InputDecoration(labelText: label, hintText: 'YYYY-MM-DD'),
    keyboardType: TextInputType.datetime,
    textInputAction: last ? TextInputAction.done : TextInputAction.next,
    onSubmitted: last ? (_) => _reviewRequest() : null,
    autocorrect: false,
    enableSuggestions: false,
    autofillHints: null,
  );

  Widget _form() => _List(
    count: 2,
    item: (context, index) => index == 0
        ? _Heading(
            'Enter school calendar dates',
            '${_category!.label} (${_category!.code}) · '
                '${widget.school.displayName}',
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Text(
                'School date at last check: '
                '${MaterialLocalizations.of(context).formatFullDate(_access!.schoolToday)}. '
                'Enter an inclusive range of 1 to 30 calendar days, starting on or after that date.',
              ),
              _dateField(_start, 'Leave start date'),
              _dateField(_end, 'Leave end date', last: true),
              if (_invalid)
                Semantics(
                  liveRegion: true,
                  child: const Text(
                    'Use real dates in YYYY-MM-DD format, in order, for 1 to 30 calendar days starting on or after the school date.',
                  ),
                ),
              FilledButton(
                onPressed: _reviewRequest,
                child: const Text('Review staff leave'),
              ),
            ],
          ),
  );

  Widget _reviewSubmit() {
    final review = _review!;
    return _List(
      count: 4,
      item: (context, index) => switch (index) {
        0 => _Heading(
          'Review staff leave',
          '${widget.school.displayName} · ${review.category.label} '
          '(${review.category.code})',
        ),
        1 => _LeaveDates(review.startsOn, review.endsOn),
        2 => Text(
          'Confirm to send only this category and date range to the school for review.',
        ),
        _ => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledButton(
              onPressed: _send,
              child: Text(
                'Confirm leave request',
              ),
            ),
            TextButton(
              onPressed: _back,
              child: Text(
                'Edit leave dates',
              ),
            ),
          ],
        ),
      },
    );
  }

  Future<void> _observeRecorded()async{
    final owner=_observation;
    if(owner==null||!owner.mayCheck||_pending!=null)return;
    final token=CancelToken();
    setState(()=>_pending=token);
    await widget.runtime.directory.observeRecordedStaffLeave(widget.school,owner,cancel:token);
    if(!mounted||!identical(_observation,owner)||!identical(_pending,token)||!owner.current)return;
    setState((){_pending=null;_observedAttempt=true;});
  }
  Widget _recordedObservation(){
    final owner=_observation,row=owner?.observed;
    return ListView(padding:const EdgeInsets.all(16),children:[
      const _Heading('Exact recorded leave observation','Read only · no new request'),
      if(row!=null)...[
        Text(row.categoryLabel),
        _LeaveDates(row.startsOn,row.endsOn),
        Text(row.state.label),
        const Text('A matching recorded leave was observed. This does not establish which attempt saved it.'),
      ]else...[
        Text(owner==null?'The exact observation is no longer available in this session.':
          _observedAttempt?'No matching recorded leave could be verified. This does not establish that nothing was saved.':
          'Check only the exact retained request. No new leave request will be sent.'),
        if(owner?.mayCheck==true)
          FilledButton(onPressed:_observeRecorded,child:const Text('Observe exact recorded leave')),
      ],
      const Text('Do not resend an unconfirmed request.'),
      TextButton(onPressed:_back,child:const Text('Return to leave home')),
    ]);
  }

  Widget _requests(StaffLeaveAccess access) {
    final runtime = widget.runtime;
    return _WorkspacePager<StaffLeavePage<OwnStaffLeave>, StaffLeaveCursor>(
      load: (after, cancel) => runtime.directory.ownStaffLeaveRequests(
        widget.school,
        access,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Leave requests could not be loaded',
      content: (data, page, first, next) => _List(
        count: data.rows.length + 3,
        item: (context, index) {
          if (index == 0) {
            return _Heading('My leave requests', widget.school.displayName);
          }
          if (index == 1) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh my leave requests',
            );
          }
          if (index == data.rows.length + 2) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.rows.isEmpty
                  ? 'No leave requests are listed on this page.'
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final row = data.rows[index - 2];
          return Card(
            child: ListTile(
              title: Text(row.categoryLabel),
              subtitle: Text(
                '${row.state.label}\n${_labelDateRange(context, row.startsOn, row.endsOn)}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _request = row;
                _stage = _LeaveScreen.detail;
              }),
            ),
          );
        },
      ),
    );
  }

  Widget _detail(StaffLeaveAccess access, OwnStaffLeave selected) {
    final runtime = widget.runtime;
    return _WorkspacePager<OwnStaffLeave, Never>(
      load: (_, cancel) => runtime.directory.ownStaffLeave(
        widget.school,
        access,
        selected,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Leave request could not be loaded',
      content: (row, page, first, _) => _List(
        count: 5,
        item: (_, index) => switch (index) {
          0 => _Heading(
            'Leave request',
            '${row.categoryLabel} · ${row.state.label}',
          ),
          1 => _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh leave request',
          ),
          2 => _LeaveDates(row.startsOn, row.endsOn),
          3 =>
            _confirmed == null
                ? const SizedBox.shrink()
                : Semantics(liveRegion: true, child: Text(_confirmed!)),
          _ =>
            !row.canWithdraw
                ? const SizedBox.shrink()
                : Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton(
                      onPressed: () => setState(() {
                        _request = row;
                        _stage = _LeaveScreen.reviewWithdraw;
                      }),
                      child: const Text('Review leave withdrawal'),
                    ),
                  ),
        },
      ),
    );
  }

  Widget _reviewWithdraw(OwnStaffLeave row) => _List(
    count: 4,
    item: (_, index) => switch (index) {
      0 => _Heading(
        'Review leave withdrawal',
        '${widget.school.displayName} · ${row.categoryLabel}',
      ),
      1 => _LeaveDates(row.startsOn, row.endsOn),
      2 => const Text(
        'Withdraw only this pending request. The school will check that it has not changed.',
      ),
      _ => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FilledButton(
            onPressed: _send,
            child: const Text('Confirm leave withdrawal'),
          ),
          TextButton(onPressed: _back, child: const Text('Keep leave request')),
        ],
      ),
    },
  );

  Widget _failure(StaffLeaveWriteIssue issue) {
    final opening = _stage == _LeaveScreen.reviewSubmit;
    final (title, copy) = switch (issue) {
      StaffLeaveWriteIssue.denied => (
        'Leave access no longer available',
        'The school does not currently allow this action.',
      ),
      StaffLeaveWriteIssue.signedOut => (
        'Your session is no longer accepted',
        'Sign in again to check your leave requests.',
      ),
      StaffLeaveWriteIssue.stale => (
        'The leave change was not accepted',
        'The category, dates or request may no longer be available, or dates may overlap another request. Reload before reviewing again.',
      ),
      StaffLeaveWriteIssue.notSent => (
        'The leave change could not be verified',
        'No change was sent this time. Check the current school records.',
      ),
      StaffLeaveWriteIssue.unconfirmed => (
        'The leave change could not be confirmed',
        opening?'The school may have received it. Only the exact recorded observation can check this request; do not resend.':
          'The school may have received it. Check the current school records before trying again.',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: _Notice(
        title,
        copy,
        actions: [
          if (issue == StaffLeaveWriteIssue.signedOut)
            ('Sign out', widget.runtime.session.signOut)
          else if (issue == StaffLeaveWriteIssue.denied)
            ('Verify leave access', _recheckAfterWrite)
          else
            (
              opening
                  ? (issue==StaffLeaveWriteIssue.unconfirmed?'Check exact recorded leave without sending':'Check my leave requests')
                  : 'Check current leave request',
              _recheckAfterWrite,
            ),
        ],
      ),
    );
  }
}

class _StaffLeaveReferenceView extends StatefulWidget {
  const _StaffLeaveReferenceView({
    required this.school,
    required this.runtime,
    required this.access,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffLeaveAccess access;

  @override
  State<_StaffLeaveReferenceView> createState() =>
      _StaffLeaveReferenceViewState();
}

class _StaffLeaveReferenceViewState extends State<_StaffLeaveReferenceView> {
  final _reference = TextEditingController();
  CancelToken? _request;
  OwnStaffLeave? _verified;
  String? _message;

  @override
  void dispose() {
    _request?.cancel();
    _reference.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (_request != null) return;
    final reference = StaffLeaveReference.tryParse(_reference.text);
    if (reference == null) {
      setState(() {
        _verified = null;
        _message = 'Enter one full leave request reference.';
      });
      return;
    }
    FocusScope.of(context).unfocus();
    final session = widget.runtime.session;
    final account = session.generation;
    final epoch = session.protectedReadEpoch;
    if (session.protectedReadsSuspended) return;
    final request = CancelToken();
    setState(() {
      _request = request;
      _verified = null;
      _message = null;
    });
    bool isCurrent() =>
        mounted &&
        identical(request, _request) &&
        !request.isCancelled &&
        session.generation == account &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;
    try {
      final row = await widget.runtime.directory.knownOwnStaffLeave(
        widget.school,
        widget.access,
        reference,
        cancel: request,
      );
      if (!isCurrent()) return;
      setState(() {
        _request = null;
        _verified = row;
      });
    } catch (_) {
      if (!isCurrent()) return;
      setState(() {
        _request = null;
        _message =
            'This reference could not be verified for your school account. '
            'No leave request was changed.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => _List(
    count: 2,
    item: (_, index) => index == 0
        ? _Heading('Check a leave request reference', widget.school.displayName)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              const Text(
                'Enter the reference from one of your own private leave '
                'requests. This only checks its current status.',
              ),
              TextField(
                controller: _reference,
                enabled: _request == null,
                decoration: const InputDecoration(
                  labelText: 'Leave request reference',
                ),
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                autofillHints: null,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _check(),
                onChanged: (_) => setState(() {
                  _verified = null;
                  _message = null;
                }),
              ),
              FilledButton(
                onPressed: _request == null ? _check : null,
                child: Text(
                  _request == null ? 'Check this reference' : 'Checking…',
                ),
              ),
              if (_message case final message?)
                Semantics(liveRegion: true, child: Text(message)),
              if (_verified case final row?) ...[
                Semantics(
                  liveRegion: true,
                  child: Text('${row.categoryLabel} · ${row.state.label}'),
                ),
                _LeaveDates(row.startsOn, row.endsOn),
              ],
            ],
          ),
  );
}

class _LeaveDates extends StatelessWidget {
  const _LeaveDates(this.start, this.end);
  final DateTime start;
  final DateTime end;

  @override
  Widget build(BuildContext context) {
    final days = end.difference(start).inDays + 1;
    return Text(
      '${_labelDateRange(context, start, end)}\n'
      '$days ${days == 1 ? 'day' : 'days'} (school calendar)',
    );
  }
}

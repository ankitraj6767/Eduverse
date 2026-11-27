part of 'workspace_screen.dart';

enum _HelpdeskScreen {
  home,
  categories,
  form,
  reviewOpen,
  tickets,
  detail,
  reviewCancel,
  notes,
}

class _MemberHelpdeskView extends StatefulWidget {
  const _MemberHelpdeskView({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_MemberHelpdeskView> createState() => _MemberHelpdeskViewState();
}

class _MemberHelpdeskViewState extends State<_MemberHelpdeskView> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _notes = GlobalKey<_MemberHelpdeskNotesViewState>();
  MemberHelpdeskAccess? _access;
  MemberHelpdeskCategory? _category;
  ReviewedHelpdeskRequest? _review;
  MemberHelpdeskTicket? _ticket;
  _HelpdeskScreen _stage = _HelpdeskScreen.home;
  HelpdeskWriteIssue? _error;
  CancelToken? _pending;
  bool _invalid = false;
  bool _retrying = false;
  String? _confirmed;

  void _clearDraft() {
    _title.clear();
    _body.clear();
    _invalid = false;
    _category = null;
    _review = null;
    _retrying = false;
  }

  @override
  void dispose() {
    _pending?.cancel();
    _title.dispose();
    _body.dispose();
    _review = null;
    _category = null;
    _ticket = null;
    super.dispose();
  }

  bool _back() {
    if (_stage == _HelpdeskScreen.home && _error == null) return false;
    if (_pending != null) {
      _pending?.cancel();
      setState(() {
        _pending = null;
        _error = HelpdeskWriteIssue.unconfirmed;
      });
      return true;
    }
    if (_error != null) {
      _recheckAfterWrite();
      return true;
    }
    if (_stage == _HelpdeskScreen.notes &&
        (_notes.currentState?._back() ?? false)) {
      return true;
    }
    setState(() {
      switch (_stage) {
        case _HelpdeskScreen.home:
          break;
        case _HelpdeskScreen.categories:
        case _HelpdeskScreen.tickets:
          _clearDraft();
          _ticket = null;
          _confirmed = null;
          _access = null;
          _stage = _HelpdeskScreen.home;
        case _HelpdeskScreen.form:
          _clearDraft();
          _stage = _HelpdeskScreen.categories;
        case _HelpdeskScreen.reviewOpen:
          if (_retrying) {
            _stage = _HelpdeskScreen.tickets;
          } else {
            _review = null;
            _stage = _HelpdeskScreen.form;
          }
        case _HelpdeskScreen.detail:
          _ticket = null;
          _confirmed = null;
          _stage = _HelpdeskScreen.tickets;
        case _HelpdeskScreen.reviewCancel:
        case _HelpdeskScreen.notes:
          _stage = _HelpdeskScreen.detail;
      }
    });
    return true;
  }

  void _reviewRequest() {
    final category = _category;
    if (category == null) return;
    final review = ReviewedHelpdeskRequest.review(
      category,
      _title.text,
      _body.text,
    );
    if (review == null) {
      setState(() => _invalid = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _review = review;
      _invalid = false;
      _stage = _HelpdeskScreen.reviewOpen;
    });
  }

  void _recheckAfterWrite() {
    final issue = _error;
    setState(() {
      _error = null;
      _confirmed = null;
      if (_stage == _HelpdeskScreen.reviewOpen) {
        if (issue == HelpdeskWriteIssue.unconfirmed ||
            issue == HelpdeskWriteIssue.notSent) {
          // Only a read-only inspection first. Retry remains an explicit
          // confirmation with exactly the same sealed request.
          _retrying = _review != null;
        } else {
          _clearDraft();
        }
        _stage = _HelpdeskScreen.tickets;
      } else {
        _stage = _ticket == null
            ? _HelpdeskScreen.tickets
            : _HelpdeskScreen.detail;
      }
    });
  }

  Future<void> _send() async {
    final access = _access;
    final review = _review;
    final ticket = _ticket;
    final opening = _stage == _HelpdeskScreen.reviewOpen;
    if (_pending != null ||
        _error != null ||
        access == null ||
        (opening
            ? review == null
            : _stage != _HelpdeskScreen.reviewCancel || ticket == null)) {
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
      _title.clear();
      _body.clear();
    });
    bool current() =>
        mounted &&
        identical(token, _pending) &&
        !token.isCancelled &&
        session.generation == account &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;
    try {
      final saved = opening
          ? await runtime.directory.submitReviewedHelpdesk(
              widget.school,
              access,
              review!,
              cancel: token,
            )
          : await runtime.directory.cancelReviewedHelpdesk(
              widget.school,
              access,
              ticket!,
              cancel: token,
            );
      if (!current()) return;
      setState(() {
        _pending = null;
        _clearDraft();
        _ticket = saved;
        _confirmed = opening
            ? 'The school confirmed your request.'
            : 'The school confirmed the cancellation.';
        _stage = _HelpdeskScreen.detail;
      });
    } on HelpdeskWriteFailure catch (failure) {
      if (!current()) return;
      _failed(failure.issue);
    } catch (_) {
      if (!current()) return;
      _failed(HelpdeskWriteIssue.unconfirmed);
    }
  }

  void _failed(HelpdeskWriteIssue issue) {
    setState(() {
      _pending = null;
      _error = issue;
      if (issue == HelpdeskWriteIssue.denied ||
          issue == HelpdeskWriteIssue.signedOut ||
          issue == HelpdeskWriteIssue.stale) {
        _clearDraft();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_pending != null) return const _Busy();
    if (_error case final issue?) return _failure(issue);
    final access = _access;
    if (access == null || _stage == _HelpdeskScreen.home) return _entry();
    return switch (_stage) {
      _HelpdeskScreen.home => _entry(),
      _HelpdeskScreen.categories => _categories(access),
      _HelpdeskScreen.form => _form(),
      _HelpdeskScreen.reviewOpen => _reviewOpen(),
      _HelpdeskScreen.tickets => _tickets(access),
      _HelpdeskScreen.detail => _detail(access, _ticket!),
      _HelpdeskScreen.reviewCancel => _reviewCancel(_ticket!),
      _HelpdeskScreen.notes => _MemberHelpdeskNotesView(
        key: _notes,
        school: widget.school,
        runtime: widget.runtime,
        access: access,
        ticket: _ticket!,
      ),
    };
  }

  Widget _entry() {
    final runtime = widget.runtime;
    return _WorkspacePager<MemberHelpdeskAccess, Never>(
      load: (_, cancel) =>
          runtime.directory.memberHelpdeskAccess(widget.school, cancel: cancel),
      signOut: runtime.session.signOut,
      errorTitle: 'Helpdesk access could not be verified',
      content: (access, _, _, _) => _List(
        count: 3,
        item: (_, index) => switch (index) {
          0 => _Heading('School helpdesk', widget.school.displayName),
          1 => Card(
            child: ListTile(
              title: const Text('My helpdesk requests'),
              subtitle: const Text(
                'See your own private requests and responses.',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _access = access;
                _stage = _HelpdeskScreen.tickets;
              }),
            ),
          ),
          _ => Card(
            child: ListTile(
              title: const Text('Open a helpdesk request'),
              subtitle: const Text('Choose a school support category.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _access = access;
                _stage = _HelpdeskScreen.categories;
              }),
            ),
          ),
        },
      ),
    );
  }

  Widget _categories(MemberHelpdeskAccess access) {
    final runtime = widget.runtime;
    return _WorkspacePager<
      MemberHelpdeskPage<MemberHelpdeskCategory>,
      MemberHelpdeskCursor
    >(
      load: (after, cancel) => runtime.directory.memberHelpdeskCategories(
        widget.school,
        access,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Support categories could not be loaded',
      content: (data, page, first, next) => _List(
        count: data.rows.length + 3,
        item: (_, index) {
          if (index == 0) {
            return _Heading(
              'Choose a support category',
              widget.school.displayName,
            );
          }
          if (index == 1) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh support categories',
            );
          }
          if (index == data.rows.length + 2) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.rows.isEmpty
                  ? 'No support categories are available on this page.'
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final category = data.rows[index - 2];
          return Card(
            child: ListTile(
              title: Text(category.label),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _category = category;
                _stage = _HelpdeskScreen.form;
              }),
            ),
          );
        },
      ),
    );
  }

  Widget _form() => _List(
    count: 2,
    item: (context, index) => index == 0
        ? _Heading('Write a helpdesk request', _category!.label)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              const Text(
                'School support staff can read this request. Do not include passwords or personal records.',
              ),
              TextField(
                controller: _title,
                maxLength: 160,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Request title'),
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: null,
              ),
              TextField(
                controller: _body,
                maxLength: 5000,
                minLines: 3,
                maxLines: 7,
                decoration: const InputDecoration(
                  labelText: 'What do you need help with?',
                ),
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: null,
              ),
              if (_invalid)
                const Text(
                  'Enter a short title and a description in plain text.',
                ),
              FilledButton(
                onPressed: _reviewRequest,
                child: const Text('Review helpdesk request'),
              ),
            ],
          ),
  );

  Widget _reviewOpen() {
    final review = _review!;
    return _List(
      count: 4,
      item: (_, index) => switch (index) {
        0 => _Heading(
          _retrying ? 'Review unchanged request' : 'Review helpdesk request',
          '${widget.school.displayName} · ${review.category.label}',
        ),
        1 => _HelpdeskTextCard(title: review.title, body: review.body),
        2 => Text(
          _retrying
              ? 'This retry sends the same text and request reference to the school.'
              : 'Confirm this request to file it in the school’s helpdesk.',
        ),
        _ => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledButton(
              onPressed: _send,
              child: Text(
                _retrying ? 'Retry same request' : 'Confirm helpdesk request',
              ),
            ),
            TextButton(
              onPressed: _back,
              child: Text(_retrying ? 'Back to my requests' : 'Edit request'),
            ),
          ],
        ),
      },
    );
  }

  Widget _tickets(MemberHelpdeskAccess access) {
    final runtime = widget.runtime;
    return _WorkspacePager<
      MemberHelpdeskPage<MemberHelpdeskTicket>,
      MemberHelpdeskCursor
    >(
      load: (after, cancel) => runtime.directory.memberHelpdeskTickets(
        widget.school,
        access,
        after: after,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Helpdesk requests could not be loaded',
      content: (data, page, first, next) => _List(
        count: data.rows.length + 4,
        item: (_, index) {
          if (index == 0) {
            return _Heading('My helpdesk requests', widget.school.displayName);
          }
          if (index == 1) {
            return _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh helpdesk requests',
            );
          }
          if (index == data.rows.length + 2) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.rows.isEmpty
                  ? 'No helpdesk requests are listed on this page.'
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          if (index == data.rows.length + 3) {
            if (!_retrying || _review == null) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'If you still cannot confirm the request, review and retry the original unchanged submission.',
                ),
                OutlinedButton(
                  onPressed: () =>
                      setState(() => _stage = _HelpdeskScreen.reviewOpen),
                  child: const Text('Review unchanged request'),
                ),
              ],
            );
          }
          final row = data.rows[index - 2];
          return Card(
            child: ListTile(
              title: Text(row.title),
              subtitle: Text('${row.categoryLabel} · ${row.state.label}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _ticket = row;
                _stage = _HelpdeskScreen.detail;
              }),
            ),
          );
        },
      ),
    );
  }

  Widget _detail(MemberHelpdeskAccess access, MemberHelpdeskTicket selected) {
    final runtime = widget.runtime;
    return _WorkspacePager<MemberHelpdeskTicket, Never>(
      load: (_, cancel) => runtime.directory.memberHelpdeskTicket(
        widget.school,
        access,
        selected,
        cancel: cancel,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Helpdesk request could not be loaded',
      content: (ticket, page, first, _) => _List(
        count: 6,
        item: (context, index) => switch (index) {
          0 => _Heading(
            'Helpdesk request',
            '${ticket.categoryLabel} · ${ticket.state.label}',
          ),
          1 => _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh request',
          ),
          2 => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_confirmed case final message?)
                Semantics(liveRegion: true, child: Text(message)),
              Text(
                'Opened (device date): ${MaterialLocalizations.of(context).formatFullDate(ticket.createdAt.toLocal())}',
              ),
            ],
          ),
          3 => _HelpdeskTextCard(
            title: ticket.title,
            body: ticket.body,
            resolution: ticket.resolution,
          ),
          4 => Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: () => setState(() {
                _ticket = ticket;
                _stage = _HelpdeskScreen.notes;
              }),
              child: const Text('View private notes'),
            ),
          ),
          _ =>
            ticket.canCancel && !_retrying
                ? Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton(
                      onPressed: () => setState(() {
                        _ticket = ticket;
                        _stage = _HelpdeskScreen.reviewCancel;
                      }),
                      child: const Text('Review request cancellation'),
                    ),
                  )
                : const SizedBox.shrink(),
        },
      ),
    );
  }

  Widget _reviewCancel(MemberHelpdeskTicket ticket) => _List(
    count: 4,
    item: (_, index) => switch (index) {
      0 => _Heading(
        'Review request cancellation',
        '${ticket.categoryLabel} · ${ticket.state.label}',
      ),
      1 => _HelpdeskTextCard(title: ticket.title, body: ticket.body),
      2 => const Text(
        'Confirm cancellation of only this request. The school will check that it has not changed.',
      ),
      _ => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FilledButton(
            onPressed: _send,
            child: const Text('Confirm request cancellation'),
          ),
          TextButton(onPressed: _back, child: const Text('Keep request')),
        ],
      ),
    },
  );

  Widget _failure(HelpdeskWriteIssue issue) {
    final opening = _stage == _HelpdeskScreen.reviewOpen;
    final (title, copy) = switch (issue) {
      HelpdeskWriteIssue.denied => (
        'Access no longer available',
        'The school no longer allows this helpdesk action.',
      ),
      HelpdeskWriteIssue.signedOut => (
        'Your session is no longer accepted',
        'Sign in again to check your requests.',
      ),
      HelpdeskWriteIssue.stale => (
        'The request could not be changed',
        'The category or ticket may have changed. Reload before reviewing again.',
      ),
      HelpdeskWriteIssue.notSent => (
        'The request could not be verified',
        'No change was sent. Check the current school records.',
      ),
      HelpdeskWriteIssue.unconfirmed => (
        'The helpdesk change could not be confirmed',
        'The school may have received it. Check the current school records before trying again.',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: _Notice(
        title,
        copy,
        actions: [
          if (issue == HelpdeskWriteIssue.signedOut)
            ('Sign out', widget.runtime.session.signOut)
          else
            (
              opening ? 'Check my helpdesk requests' : 'Check current request',
              _recheckAfterWrite,
            ),
        ],
      ),
    );
  }
}

class _HelpdeskTextCard extends StatelessWidget {
  const _HelpdeskTextCard({
    required this.title,
    required this.body,
    this.resolution,
  });

  final String title;
  final String body;
  final String? resolution;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 12,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleMedium),
          ),
          Text(body),
          if (resolution case final response?) ...[
            Semantics(header: true, child: const Text('School response')),
            Text(response),
          ],
        ],
      ),
    ),
  );
}

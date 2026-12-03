part of 'workspace_screen.dart';

enum _NoteMode { list, compose, review }

class _MemberHelpdeskNotesView extends StatefulWidget {
  const _MemberHelpdeskNotesView({
    required this.school,
    required this.runtime,
    required this.access,
    required this.ticket,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final MemberHelpdeskAccess access;
  final MemberHelpdeskTicket ticket;

  @override
  State<_MemberHelpdeskNotesView> createState() =>
      _MemberHelpdeskNotesViewState();
}

class _MemberHelpdeskNotesViewState extends State<_MemberHelpdeskNotesView> {
  final _entry = TextEditingController();
  _NoteMode _mode = _NoteMode.list;
  MemberHelpdeskNotesPage? _source;
  ReviewedHelpdeskNote? _review;
  CancelToken? _sending;
  HelpdeskWriteIssue? _issue;
  bool _badInput = false;
  bool _retry = false;
  bool _confirmed = false;
  ({HelpdeskNoteCursor after, int page, Object revision})? _notesRefresh;

  @override
  void dispose() {
    _sending?.cancel();
    _entry.dispose();
    _review = null;
    _source = null;
    super.dispose();
  }

  bool _back() {
    if (_sending != null) {
      _sending?.cancel();
      setState(() {
        _sending = null;
        _issue = HelpdeskWriteIssue.unconfirmed;
      });
      return true;
    }
    if (_issue != null) {
      _reopenNotes();
      return true;
    }
    if (_mode == _NoteMode.list) return false;
    setState(() {
      if (_mode == _NoteMode.review && !_retry) {
        _review = null;
        _mode = _NoteMode.compose;
      } else {
        _mode = _NoteMode.list;
        _entry.clear();
      }
    });
    return true;
  }

  void _reopenNotes() {
    final problem = _issue;
    setState(() {
      _issue = null;
      _mode = _NoteMode.list;
      _confirmed = false;
      _retry =
          _review != null &&
          (problem == HelpdeskWriteIssue.unconfirmed ||
              problem == HelpdeskWriteIssue.notSent);
      if (!_retry) _review = null;
      _source = null;
      _notesRefresh = null;
      _entry.clear();
    });
  }

  void _reviewText() {
    final source = _source;
    if (source == null) return;
    final review = ReviewedHelpdeskNote.review(source, _entry.text);
    if (review == null) {
      setState(() => _badInput = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _badInput = false;
      _review = review;
      _mode = _NoteMode.review;
    });
  }

  Future<void> _append() async {
    final note = _review;
    if (_sending != null || note == null || _issue != null) return;
    final runtime = widget.runtime;
    final session = runtime.session;
    final epoch = session.protectedReadEpoch;
    final account = session.generation;
    final token = CancelToken();
    setState(() {
      _sending = token;
      _entry.clear();
      _source = null;
    });
    bool current() =>
        mounted &&
        identical(token, _sending) &&
        !token.isCancelled &&
        session.generation == account &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;
    try {
      await runtime.directory.submitReviewedHelpdeskNote(
        widget.school,
        widget.access,
        note,
        cancel: token,
      );
      if (!current()) return;
      setState(() {
        _sending = null;
        _review = null;
        _retry = false;
        _confirmed = true;
        _mode = _NoteMode.list;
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
      _sending = null;
      _issue = issue;
      _confirmed = false;
      if (issue != HelpdeskWriteIssue.unconfirmed &&
          issue != HelpdeskWriteIssue.notSent) {
        _review = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_sending != null) return const _Busy();
    if (_issue case final issue?) return _failure(issue);
    return switch (_mode) {
      _NoteMode.list => _notes(),
      _NoteMode.compose => _compose(),
      _NoteMode.review => _reviewNote(_review!),
    };
  }

  Widget _notes() {
    final runtime = widget.runtime;
    final refresh = _notesRefresh;
    final pager = _WorkspacePager<
      ({MemberHelpdeskNotesPage data, HelpdeskNoteCursor? after}),
      HelpdeskNoteCursor
    >(
      initialPosition: refresh == null
          ? null
          : (after: refresh.after, page: refresh.page),
      load: (after, cancel) async => (
        data: await runtime.directory.memberHelpdeskNotes(
          widget.school,
          widget.access,
          widget.ticket,
          after: after,
          cancel: cancel,
        ),
        after: after,
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Ticket notes could not be loaded',
      content: (loaded, page, first, next) => _List(
        count: loaded.data.notes.length + 5,
        item: (context, index) {
          final data = loaded.data;
          if (index == 0) {
            return _Heading(
              'Private ticket notes',
              '${data.ticket.title} · ${data.ticket.state.label}',
            );
          }
          if (index == 1) {
            final start = _WorkspacePageStart(
              page: page,
              first: first,
              label: 'Refresh notes',
            );
            final after = loaded.after;
            if (after == null) return start;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                start,
                OutlinedButton(
                  onPressed: () => setState(() {
                    _notesRefresh = (
                      after: after,
                      page: page,
                      revision: Object(),
                    );
                    _confirmed = false;
                  }),
                  child: const Text('Refresh this notes page'),
                ),
              ],
            );
          }
          if (index == 2) {
            return Semantics(
              liveRegion: true,
              child: Text(
                _confirmed
                    ? 'Your note was saved to this ticket.'
                    : data.canWrite
                    ? 'Only you and authorized school support can read these notes.'
                    : 'This request is closed. Its notes are read-only.',
              ),
            );
          }
          if (index == 3) {
            if (!data.canWrite) return const SizedBox.shrink();
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton(
                onPressed: () => setState(() {
                  _confirmed = false;
                  _notesRefresh = null;
                  if (_retry && _review != null) {
                    _mode = _NoteMode.review;
                  } else {
                    _source = data;
                    _mode = _NoteMode.compose;
                  }
                }),
                child: Text(
                  _retry && _review != null
                      ? 'Review unchanged note'
                      : 'Add a private note',
                ),
              ),
            );
          }
          if (index == data.notes.length + 4) {
            return _WorkspacePageEnd(
              page: page,
              empty: data.notes.isEmpty
                  ? 'No private notes are listed on this page.'
                  : null,
              onNext: data.next == null ? null : () => next(data.next!),
            );
          }
          final note = data.notes[index - 4];
          final date = MaterialLocalizations.of(
            context,
          ).formatFullDate(note.createdAt.toLocal());
          return _HelpdeskTextCard(
            title: '${note.author.label} · $date (device date)',
            body: note.body,
          );
        },
      ),
    );
    return KeyedSubtree(
      key: refresh == null ? null : ObjectKey(refresh.revision),
      child: pager,
    );
  }

  Widget _compose() => _List(
    count: 2,
    item: (context, index) => index == 0
        ? _Heading('Write a private note', widget.ticket.title)
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              const Text(
                'Do not include passwords or personal records. This note stays in the school helpdesk.',
              ),
              TextField(
                controller: _entry,
                minLines: 3,
                maxLines: 7,
                maxLength: 2400,
                decoration: const InputDecoration(labelText: 'Note'),
                keyboardType: TextInputType.multiline,
                autocorrect: false,
                enableSuggestions: false,
                autofillHints: null,
              ),
              if (_badInput)
                Semantics(
                  liveRegion: true,
                  child: const Text(
                    'Enter a note in plain text, up to 2,400 characters.',
                  ),
                ),
              FilledButton(
                onPressed: _reviewText,
                child: const Text('Review note'),
              ),
            ],
          ),
  );

  Widget _reviewNote(ReviewedHelpdeskNote note) => _List(
    count: 4,
    item: (_, index) => switch (index) {
      0 => _Heading(
        _retry ? 'Review unchanged note' : 'Review note',
        widget.ticket.title,
      ),
      1 => _HelpdeskTextCard(title: 'Your note', body: note.body),
      2 => Text(
        _retry
            ? 'This retry sends the same note to the same school ticket.'
            : 'Confirm to add only this note to the selected school ticket.',
      ),
      _ => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FilledButton(
            onPressed: _append,
            child: Text(_retry ? 'Retry same note' : 'Confirm private note'),
          ),
          TextButton(
            onPressed: _back,
            child: Text(_retry ? 'Back to notes' : 'Edit note'),
          ),
        ],
      ),
    },
  );

  Widget _failure(HelpdeskWriteIssue issue) {
    final (title, text) = switch (issue) {
      HelpdeskWriteIssue.denied => (
        'Access no longer available',
        'The school no longer allows this note.',
      ),
      HelpdeskWriteIssue.signedOut => (
        'Your session is no longer accepted',
        'Sign in again to check the ticket history.',
      ),
      HelpdeskWriteIssue.stale => (
        'The note could not be added',
        'Check the current ticket. It may have closed or stopped accepting notes.',
      ),
      HelpdeskWriteIssue.notSent => (
        'The note could not be verified',
        'Nothing was sent. Check the current ticket history.',
      ),
      HelpdeskWriteIssue.unconfirmed => (
        'The note could not be confirmed',
        'The school may have received it. Check ticket notes before trying again.',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: _Notice(
        title,
        text,
        actions: [
          if (issue == HelpdeskWriteIssue.signedOut)
            ('Sign out', widget.runtime.session.signOut)
          else
            ('Check ticket notes', _reopenNotes),
        ],
      ),
    );
  }
}

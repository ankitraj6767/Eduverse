part of 'workspace_screen.dart';

enum _StaffSurveyStage { invitations, ballot, review, checked }

class _StaffSurveysView extends StatefulWidget {
  const _StaffSurveysView({
    required this.school,
    required this.runtime,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffSurveysView> createState() => _StaffSurveysViewState();
}

class _StaffSurveysViewState extends State<_StaffSurveysView> {
  _StaffSurveyStage _stage = _StaffSurveyStage.invitations;
  StaffSurveyInvitation? _selected;
  ReviewedStaffSurveyBallot? _review;
  StaffSurveyRetry? _retry;
  CancelToken? _pending;
  StaffSurveyWriteIssue? _issue;
  bool _submitted = false;
  bool _closed = false;

  @override
  void dispose() {
    _pending?.cancel();
    _clearReview();
    _selected = null;
    super.dispose();
  }

  void _clearReview() {
    _review = null;
    _retry = null;
  }

  void _invitations() => setState(() {
    _clearReview();
    _selected = null;
    _issue = null;
    _submitted = false;
    _closed = false;
    _stage = _StaffSurveyStage.invitations;
  });

  void _openBallot() => setState(() {
    _clearReview();
    _issue = null;
    _submitted = false;
    _closed = false;
    _stage = _StaffSurveyStage.ballot;
  });

  bool _back() {
    if (_pending != null) {
      _pending?.cancel();
      setState(() {
        _pending = null;
        _clearReview();
        _issue = StaffSurveyWriteIssue.unconfirmed;
      });
      return true;
    }
    if (_stage == _StaffSurveyStage.invitations) return false;
    if (_issue != null ||
        _submitted ||
        _closed ||
        _stage == _StaffSurveyStage.ballot) {
      _invitations();
    } else {
      _openBallot();
    }
    return true;
  }

  bool Function() _begin(CancelToken token) {
    final session = widget.runtime.session;
    final generation = session.generation;
    final epoch = session.protectedReadEpoch;
    setState(() => _pending = token);
    return () =>
        mounted &&
        identical(_pending, token) &&
        !token.isCancelled &&
        session.generation == generation &&
        session.protectedReadEpoch == epoch &&
        !session.protectedReadsSuspended;
  }

  Future<void> _submit() async {
    final review = _review;
    final retry = _retry;
    if (_pending != null ||
        _submitted ||
        _issue != null ||
        _stage != _StaffSurveyStage.review ||
        review == null) {
      return;
    }
    final token = CancelToken();
    final current = _begin(token);
    try {
      final directory = widget.runtime.directory;
      if (retry != null) {
        await directory.retryReviewedStaffSurvey(
          widget.school,
          retry,
          cancel: token,
        );
      } else {
        await directory.submitReviewedStaffSurvey(
          widget.school,
          review,
          cancel: token,
        );
      }
      if (!current()) return;
      setState(() {
        _pending = null;
        _clearReview();
        _submitted = true;
      });
    } on StaffSurveyWriteFailure catch (error) {
      if (!current()) return;
      setState(() {
        _pending = null;
        _issue = error.issue;
        if (error.issue != StaffSurveyWriteIssue.unconfirmed || retry != null) {
          _clearReview();
        }
      });
    } catch (_) {
      if (!current()) return;
      setState(() {
        _pending = null;
        _clearReview();
        _issue = StaffSurveyWriteIssue.unconfirmed;
      });
    }
  }

  Future<void> _checkStatus() async {
    final review = _review;
    if (_pending != null) return;
    if (review == null) {
      _openBallot();
      return;
    }
    final token = CancelToken();
    final current = _begin(token);
    try {
      final status = await widget.runtime.directory.checkStaffSurveySubmission(
        widget.school,
        review,
        cancel: token,
      );
      if (!current()) return;
      setState(() {
        _pending = null;
        _issue = null;
        _submitted = status.submitted;
        _closed = !status.open;
        _retry = status.retry;
        if (status.retry == null) _clearReview();
        _stage = _StaffSurveyStage.checked;
      });
    } on DirectoryFailure catch (error) {
      if (!current()) return;
      setState(() {
        _pending = null;
        _clearReview();
        _issue = switch (error.kind) {
          DirectoryFailureKind.signInRequired =>
            StaffSurveyWriteIssue.signedOut,
          DirectoryFailureKind.forbidden => StaffSurveyWriteIssue.denied,
          _ => StaffSurveyWriteIssue.unconfirmed,
        };
      });
    } catch (_) {
      if (!current()) return;
      setState(() {
        _pending = null;
        _clearReview();
        _issue = StaffSurveyWriteIssue.unconfirmed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_pending != null) return const _Busy();
    if (_issue case final issue?) return _failure(issue);
    if (_submitted || _closed) return _status(submitted: _submitted);
    return KeyedSubtree(
      key: ValueKey(_stage),
      child: switch (_stage) {
        _StaffSurveyStage.invitations => _list(),
        _StaffSurveyStage.ballot => _ballot(_selected!),
        _StaffSurveyStage.review => _confirmation(_review!),
        _StaffSurveyStage.checked => _checked(),
      },
    );
  }

  Widget _list() => _WorkspacePager<StaffSurveyPage, StaffSurveyCursor>(
    load: (after, cancel) => widget.runtime.directory.staffSurveyInvitations(
      widget.school,
      after: after,
      cancel: cancel,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Staff surveys could not be loaded',
    content: (data, page, first, next) => _List(
      count: data.invitations.length + 4,
      item: (_, index) {
        if (index == 0) {
          return _Heading('Staff surveys', widget.school.displayName);
        }
        if (index == 1) return _StaffSurveyPrivacy(data.notice);
        if (index == 2) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh staff surveys',
          );
        }
        if (index == data.invitations.length + 3) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.invitations.isEmpty
                ? (page == 1
                      ? 'No staff surveys are open.'
                      : 'No further open surveys were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        final invite = data.invitations[index - 3];
        return Card(
          child: ListTile(
            title: Text(invite.title),
            subtitle: const Text('View an optional staff survey'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() {
              _selected = invite;
              _stage = _StaffSurveyStage.ballot;
            }),
          ),
        );
      },
    ),
  );

  Widget _ballot(StaffSurveyInvitation invite) =>
      _WorkspacePager<StaffSurveyBallot, Never>(
        load: (_, cancel) => widget.runtime.directory.staffSurveyBallot(
          widget.school,
          invite,
          cancel: cancel,
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'This ballot could not be verified',
        content: (form, _, _, _) => !form.open || form.submitted
            ? _status(submitted: form.submitted)
            : _StaffSurveyForm(
                key: ObjectKey(form),
                form: form,
                review: (review) => setState(() {
                  _review = review;
                  _stage = _StaffSurveyStage.review;
                }),
              ),
      );

  Widget _status({required bool submitted}) => Semantics(
    liveRegion: true,
    child: _Notice(
      submitted ? 'Response submitted' : 'This survey is closed',
      submitted
          ? 'Your ballot is recorded. Individual choices are not shown here.'
          : 'No ballot was submitted for this account.',
      actions: [('Back to staff surveys', _invitations)],
    ),
  );

  Widget _checked() => _retry == null
      ? _Notice(
          'No response recorded',
          'The previous ballot cannot be retried. Open the current form before making a new choice.',
          actions: [('Open current ballot', _openBallot)],
        )
      : _Notice(
          'No response recorded',
          'You may review the original unchanged ballot and retry it once.',
          actions: [
            (
              'Review unchanged choices',
              () => setState(() => _stage = _StaffSurveyStage.review),
            ),
            ('Back to staff surveys', _invitations),
          ],
        );

  Widget _confirmation(ReviewedStaffSurveyBallot review) => _List(
    count: review.picks.length + 3,
    item: (_, index) {
      if (index == 0) {
        return _Heading(
          _retry == null ? 'Review your choices' : 'Review unchanged choices',
          review.ballot.invitation.title,
        );
      }
      if (index == 1) return _StaffSurveyPrivacy(review.ballot.notice);
      if (index == review.picks.length + 2) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(
              _retry == null
                  ? 'Confirm once to submit all choices. You cannot edit or withdraw the ballot afterward.'
                  : 'This retries the original ballot, with the same choices and request.',
            ),
            FilledButton(
              onPressed: _submit,
              child: Text(
                _retry == null
                    ? 'Submit confidential ballot'
                    : 'Retry original ballot',
              ),
            ),
            TextButton(
              onPressed: _back,
              child: const Text('Go back without sending'),
            ),
          ],
        );
      }
      final question = review.ballot.questions[index - 2];
      return _StaffSurveyQuestionCard(
        prompt: question.prompt,
        children: [
          Text('Your choice: ${question.choices[review.picks[index - 2]]}'),
        ],
      );
    },
  );

  Widget _failure(StaffSurveyWriteIssue issue) {
    final (title, body) = switch (issue) {
      StaffSurveyWriteIssue.denied => (
        'Survey access is unavailable',
        'The school could not verify that you can respond.',
      ),
      StaffSurveyWriteIssue.signedOut => (
        'Your session is no longer accepted',
        'Sign in again to check your ballot.',
      ),
      StaffSurveyWriteIssue.stale => (
        'The ballot was not accepted',
        'The form may have closed or a ballot is already recorded. Check your status.',
      ),
      StaffSurveyWriteIssue.notSent => (
        'The ballot could not be verified',
        'Nothing was sent. Check the current form before reviewing again.',
      ),
      StaffSurveyWriteIssue.unconfirmed => (
        'Submission could not be confirmed',
        'The school may have received your ballot. Check your status first.',
      ),
    };
    return Semantics(
      liveRegion: true,
      child: _Notice(
        title,
        body,
        actions: [
          if (issue == StaffSurveyWriteIssue.signedOut)
            ('Sign out', widget.runtime.session.signOut)
          else
            ('Check my ballot status', _checkStatus),
        ],
      ),
    );
  }
}

class _StaffSurveyPrivacy extends StatelessWidget {
  const _StaffSurveyPrivacy(this.notice);
  final String notice;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(notice),
          const Text(
            'Taking part is optional. Nothing is sent until you explicitly confirm.',
          ),
        ],
      ),
    ),
  );
}

class _StaffSurveyForm extends StatefulWidget {
  const _StaffSurveyForm({required this.form, required this.review, super.key});
  final StaffSurveyBallot form;
  final ValueChanged<ReviewedStaffSurveyBallot> review;

  @override
  State<_StaffSurveyForm> createState() => _StaffSurveyFormState();
}

class _StaffSurveyFormState extends State<_StaffSurveyForm> {
  final _picks = <int, int>{};

  @override
  void dispose() {
    _picks.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final questions = widget.form.questions;
    return _List(
      count: questions.length + 3,
      item: (_, index) {
        if (index == 0) {
          return _Heading(widget.form.invitation.title, 'Staff survey');
        }
        if (index == 1) return _StaffSurveyPrivacy(widget.form.notice);
        if (index == questions.length + 2) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  'Answered ${_picks.length} of ${questions.length} questions',
                ),
              ),
              FilledButton(
                onPressed: _picks.length != questions.length
                    ? null
                    : () {
                        final review = ReviewedStaffSurveyBallot.review(
                          widget.form,
                          List.generate(questions.length, (i) => _picks[i]!),
                        );
                        if (review != null) widget.review(review);
                      },
                child: const Text('Review ballot'),
              ),
            ],
          );
        }
        final questionIndex = index - 2;
        final question = questions[questionIndex];
        return _StaffSurveyQuestionCard(
          prompt: question.prompt,
          children: [
            for (var choice = 0; choice < question.choices.length; choice++)
              Semantics(
                selected: _picks[questionIndex] == choice,
                child: OutlinedButton(
                  onPressed: () =>
                      setState(() => _picks[questionIndex] = choice),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      '${_picks[questionIndex] == choice ? 'Selected: ' : ''}${question.choices[choice]}',
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _StaffSurveyQuestionCard extends StatelessWidget {
  const _StaffSurveyQuestionCard({
    required this.prompt,
    required this.children,
  });
  final String prompt;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(prompt, style: Theme.of(context).textTheme.titleMedium),
          ),
          ...children,
        ],
      ),
    ),
  );
}

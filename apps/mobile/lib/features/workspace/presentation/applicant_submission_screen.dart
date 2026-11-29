import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/workspace_session.dart';
import '../data/school_directory.dart';
import '../data/workspace_providers.dart';
import 'workspace_lifecycle.dart';

class ApplicantSubmissionRoute extends ConsumerWidget {
  const ApplicantSubmissionRoute({
    required this.rawSlug,
    required this.rawFormKey,
    super.key,
  });

  final String rawSlug;
  final String rawFormKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final address = ApplicantStatusAddress.tryParse(rawSlug, rawFormKey);
    if (address == null) {
      return const _ApplicationFrame(
        back: '/',
        children: [
          Text('This application address is not available.'),
          Text('Reopen the exact form from the school’s public profile.'),
        ],
      );
    }
    final runtime = ref.watch(workspaceProvider);
    if (runtime == null) {
      return _ApplicationFrame(
        back: address.publicPreview,
        children: const [
          Text('Private sign-in is unavailable in this build.'),
          Text('Use the school’s original application page.'),
        ],
      );
    }

    return WorkspaceLifecycle(
      key: ValueKey((address.slug, address.formKey)),
      child: ListenableBuilder(
        listenable: runtime.session,
        builder: (context, _) {
          final session = runtime.session;
          if (session.phase == SessionPhase.signedIn) {
            return _ApplicationComposer(
              key: ValueKey((
                session.generation,
                session.protectedReadEpoch,
                address.slug,
                address.formKey,
              )),
              address: address,
              runtime: runtime,
            );
          }
          return _ApplicationFrame(
            back: address.publicPreview,
            children: switch (session.phase) {
              SessionPhase.loading => const [
                CircularProgressIndicator(semanticsLabel: 'Preparing sign-in'),
              ],
              SessionPhase.signedOut => [
                Text(
                  session.browserLogoutUnconfirmed
                      ? 'App sign-out finished, but browser sign-out was not confirmed. Sign out of the browser on shared devices.'
                      : 'Sign in with your verified account before entering applicant details.',
                ),
                if (session.signInFailed)
                  const Text('Sign-in could not be completed. Try again.'),
                FilledButton(
                  onPressed: session.signIn,
                  child: const Text('Sign in'),
                ),
              ],
              SessionPhase.restoreFailed => [
                const Text('Could not restore the private session.'),
                OutlinedButton(
                  onPressed: session.restore,
                  child: const Text('Retry session'),
                ),
                OutlinedButton(
                  onPressed: session.signOut,
                  child: const Text('Remove saved session'),
                ),
              ],
              SessionPhase.eraseFailed => [
                const Text('The private session remains locked.'),
                OutlinedButton(
                  onPressed: session.signOut,
                  child: const Text('Retry removal'),
                ),
              ],
              SessionPhase.signedIn => const [],
            },
          );
        },
      ),
    );
  }
}

class _ApplicationComposer extends StatefulWidget {
  const _ApplicationComposer({
    required this.address,
    required this.runtime,
    super.key,
  });

  final ApplicantStatusAddress address;
  final WorkspaceRuntime runtime;

  @override
  State<_ApplicationComposer> createState() => _ApplicationComposerState();
}

class _ApplicationComposerState extends State<_ApplicationComposer> {
  final _name = TextEditingController();
  final _answers = <String, String>{};
  ApplicantSubmissionAccess? _form;
  ReviewedApplicantSubmission? _review;
  CancelToken? _request;
  Timer? _draftTimer;
  String? _message;
  bool _checkStatusOnly = false;
  bool _confirming = false;

  void _forget() {
    _draftTimer?.cancel();
    _draftTimer = null;
    _name.clear();
    _answers.clear();
    _review = null;
    _form = null;
  }

  Future<void> _open() async {
    if (_request != null || _checkStatusOnly) return;
    await _perform(confirming: false);
  }

  Future<void> _submit() async {
    final review = _review;
    if (_request != null || review == null || _checkStatusOnly) return;
    await _perform(confirming: true, review: review);
  }

  Future<void> _perform({
    required bool confirming,
    ReviewedApplicantSubmission? review,
  }) async {
    final session = widget.runtime.session;
    final account = session.generation;
    final epoch = session.protectedReadEpoch;
    final request = CancelToken();
    bool current() =>
        mounted &&
        identical(_request, request) &&
        session.phase == SessionPhase.signedIn &&
        !session.protectedReadsSuspended &&
        session.generation == account &&
        session.protectedReadEpoch == epoch;
    setState(() {
      _forget();
      _request = request;
      _confirming = confirming;
      _message = null;
    });
    final deadline = Timer(const Duration(seconds: 25), request.cancel);
    ApplicantSubmissionAccess? next;
    String? message;
    var statusOnly = false;
    try {
      if (!confirming) {
        next = await widget.runtime.directory.openApplicantSubmission(
          widget.address,
          cancel: request,
        );
      } else {
        await widget.runtime.directory.confirmApplicantSubmission(
          widget.address,
          review!,
          cancel: request,
        );
        statusOnly = true;
        message =
            'The school responded. It may already have had an application for this account. Check the application status; this does not confirm which details were stored.';
      }
    } on ApplicantSubmissionFailure catch (failure) {
      statusOnly = failure.issue == ApplicantSubmissionIssue.unconfirmed;
      message = statusOnly
          ? 'The request may have reached the school. Check your application status. No second request was sent.'
          : confirming
          ? 'This review was not sent. Check your application status before starting again.'
          : 'This form could not be opened for this account. Check your application status or return to the school’s form.';
    } finally {
      deadline.cancel();
    }
    if (!current()) return;
    setState(() {
      _request = null;
      _confirming = false;
      _message = message;
      _checkStatusOnly = statusOnly;
      _form = next;
      if (next case final access?) {
        _draftTimer = Timer(access.remaining, () {
          if (!mounted || !identical(_form, access)) return;
          setState(() {
            _forget();
            _message = 'The private draft expired. No application was sent.';
          });
        });
      }
    });
  }

  void _reviewDraft(ApplicantSubmissionAccess form) {
    if (!identical(_form, form)) return;
    final review = widget.runtime.directory.reviewApplicantSubmission(
      widget.address,
      form,
      applicantName: _name.text,
      answers: _answers,
    );
    setState(() {
      _review = review;
      _message = review == null
          ? 'Enter the applicant name and choose all required answers.'
          : null;
      if (review != null) {
        _name.clear();
        _answers.clear();
      }
    });
  }

  @override
  void dispose() {
    _request?.cancel();
    _draftTimer?.cancel();
    _name.dispose();
    _answers.clear();
    _review = null;
    _form = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final form = _form;
    final review = _review;
    final submitting = _request != null && _confirming;
    return _ApplicationFrame(
      back: widget.address.publicPreview,
      onSignOut: widget.runtime.session.signOut,
      children: [
        const Text(
          'Use this form only for the applicant you are authorized to represent.',
        ),
        if (_message case final message?)
          Semantics(liveRegion: true, child: Text(message)),
        OutlinedButton(
          onPressed: submitting
              ? null
              : () => context.goNamed(
                  'applicant-status',
                  pathParameters: {
                    'slug': widget.address.slug.value,
                    'formKey': widget.address.formKey.value,
                  },
                ),
          child: const Text('Go to my application status'),
        ),
        if (submitting)
          Semantics(
            liveRegion: true,
            child: const Text(
              'Wait for the school’s response before checking status here. Leaving this screen does not confirm whether the school received the application.',
            ),
          ),
        if (_request != null)
          CircularProgressIndicator(
            semanticsLabel: _confirming
                ? 'Waiting for the school’s response'
                : 'Checking the exact school form',
          )
        else if (form != null && review != null) ...[
          Semantics(
            header: true,
            child: Text(
              'Review before sending',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Text(form.form.title),
          Text('Applicant: ${review.applicantName}'),
          for (final question in form.form.questions)
            Text(
              '${question.label}: ${review.answers[question.key] ?? "Not answered"}',
            ),
          const Text(
            'The school receives the applicant name and selected answers. An application is not confirmation of admission or enrollment.',
          ),
          FilledButton(
            onPressed: _submit,
            child: const Text('Confirm and send application'),
          ),
          OutlinedButton(
            onPressed: () => setState(() {
              _forget();
              _message = 'Review discarded. No application was sent.';
            }),
            child: const Text('Discard review'),
          ),
        ] else if (form != null) ...[
          Semantics(
            header: true,
            child: Text(
              form.form.title,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          if (form.form.guidance.trim().isNotEmpty) Text(form.form.guidance),
          TextField(
            key: const ValueKey('private-applicant-name'),
            controller: _name,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            autofillHints: null,
            maxLength: 160,
            decoration: const InputDecoration(
              labelText: 'Applicant name (required)',
            ),
          ),
          for (final question in form.form.questions) ...[
            Text(
              '${question.label} (${question.required ? "required" : "optional"})',
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (!question.required)
                  ChoiceChip(
                    label: const Text('No answer'),
                    selected: !_answers.containsKey(question.key),
                    onSelected: (_) =>
                        setState(() => _answers.remove(question.key)),
                  ),
                for (final option in question.options)
                  ChoiceChip(
                    label: Text(option),
                    selected: _answers[question.key] == option,
                    onSelected: (_) =>
                        setState(() => _answers[question.key] = option),
                  ),
              ],
            ),
          ],
          FilledButton(
            onPressed: () => _reviewDraft(form),
            child: const Text('Review application'),
          ),
        ] else if (!_checkStatusOnly)
          FilledButton(
            onPressed: _open,
            child: const Text('Check and open this form'),
          ),
      ],
    );
  }
}

class _ApplicationFrame extends StatelessWidget {
  const _ApplicationFrame({
    required this.back,
    required this.children,
    this.onSignOut,
  });

  final String back;
  final List<Widget> children;
  final VoidCallback? onSignOut;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        tooltip: 'Back to public preview',
        onPressed: () => context.go(back),
        icon: const Icon(Icons.arrow_back),
      ),
      title: const Text('Private application'),
      actions: [
        if (onSignOut != null)
          IconButton(
            onPressed: onSignOut,
            icon: const Icon(Icons.logout),
            tooltip: 'Sign out',
          ),
      ],
    ),
    body: SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: children,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

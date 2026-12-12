import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/workspace_session.dart';
import '../data/school_directory.dart';
import '../data/workspace_providers.dart';
import 'workspace_lifecycle.dart';

class ApplicantStatusRoute extends StatelessWidget {
  const ApplicantStatusRoute({
    super.key,
    required this.rawSlug,
    required this.rawFormKey,
  });

  final String rawSlug;
  final String rawFormKey;

  @override
  Widget build(BuildContext context) {
    final address = ApplicantStatusAddress.tryParse(rawSlug, rawFormKey);
    if (address == null) {
      return const _ApplicantFrame(
        back: '/',
        children: [
          Text('This application address is not available.'),
          Text('Open the exact admission form you used to apply.'),
        ],
      );
    }
    return WorkspaceLifecycle(
      key: ValueKey((address.slug, address.formKey)),
      child: _ApplicantStatusScreen(address),
    );
  }
}

class _ApplicantStatusScreen extends ConsumerWidget {
  const _ApplicantStatusScreen(this.address);

  final ApplicantStatusAddress address;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runtime = ref.watch(workspaceProvider);
    if (runtime == null) {
      return _ApplicantFrame(
        back: address.publicPreview,
        children: const [
          Text('Private sign-in is unavailable in this build.'),
          Text(
            'Use the original school application page to check your status.',
          ),
        ],
      );
    }
    final session = runtime.session;
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        if (session.phase == SessionPhase.signedIn) {
          return _ApplicantLookup(
            key: ValueKey((address.slug, address.formKey, session.generation)),
            address: address,
            runtime: runtime,
          );
        }
        return _ApplicantFrame(
          back: address.publicPreview,
          children: switch (session.phase) {
            SessionPhase.loading => const [
              CircularProgressIndicator(semanticsLabel: 'Preparing sign-in'),
            ],
            SessionPhase.signedOut => [
              Text(
                session.browserLogoutUnconfirmed
                    ? 'The app is signed out. Browser sign-out was not confirmed. On a shared device, sign out in the browser too.'
                    : session.signInFailed
                    ? 'Sign-in could not be completed. Try again.'
                    : 'Sign in with the same verified account you originally used to apply.',
              ),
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
              const Text(
                'The saved session could not be removed. Application status stays hidden.',
              ),
              OutlinedButton(
                onPressed: session.signOut,
                child: const Text('Retry removal'),
              ),
            ],
            SessionPhase.signedIn => const [],
          },
        );
      },
    );
  }
}

enum _StatusProblem { exactUnavailable, requestFailed, signIn }

class _ApplicantLookup extends StatefulWidget {
  const _ApplicantLookup({
    super.key,
    required this.address,
    required this.runtime,
  });

  final ApplicantStatusAddress address;
  final WorkspaceRuntime runtime;

  @override
  State<_ApplicantLookup> createState() => _ApplicantLookupState();
}

class _ApplicantLookupState extends State<_ApplicantLookup> {
  CancelToken? _request;
  Timer? _statusDeadline;
  Timer? _reviewDeadline;
  ApplicantStatus? _result;
  _StatusProblem? _problem;
  ReviewedApplicantCancellation? _cancellation;
  String? _cancellationNotice;
  bool _checkingCancellation = false;

  Future<void> _check() async {
    if (_request != null) return;
    final session = widget.runtime.session;
    final account = session.generation;
    final epoch = session.protectedReadEpoch;
    final request = CancelToken();
    bool current() =>
        mounted &&
        identical(_request, request) &&
        !request.isCancelled &&
        session.phase == SessionPhase.signedIn &&
        !session.protectedReadsSuspended &&
        session.generation == account &&
        session.protectedReadEpoch == epoch;
    setState(() {
      _request = request;
      _result = null;
      _problem = null;
      _cancellation = null;
      _cancellationNotice = null;
    });
    // The transport's receive timeout is between chunks, not for the whole
    // lookup. Retire this read even if transport cleanup has not finished.
    final deadline = _statusDeadline = Timer(const Duration(seconds: 25), () {
      if (!current()) return;
      setState(() {
        _request = null;
        _problem = _StatusProblem.requestFailed;
      });
      request.cancel();
    });
    ApplicantStatus? result;
    _StatusProblem? problem;
    try {
      result = await widget.runtime.directory.verifiedApplicantStatus(
        widget.address,
        cancel: request,
      );
      if (result == null) problem = _StatusProblem.exactUnavailable;
    } on DirectoryFailure catch (failure) {
      problem = switch (failure.kind) {
        DirectoryFailureKind.forbidden => _StatusProblem.exactUnavailable,
        DirectoryFailureKind.signInRequired => _StatusProblem.signIn,
        _ => _StatusProblem.requestFailed,
      };
    } catch (_) {
      problem = _StatusProblem.requestFailed;
    } finally {
      deadline.cancel();
      if (identical(_statusDeadline, deadline)) _statusDeadline = null;
    }
    if (!current()) return;
    setState(() {
      _request = null;
      _result = result;
      _problem = problem;
    });
  }

  Future<void> _applicantCancellation({required bool confirm}) async {
    final open = _result;
    final reviewed = _cancellation;
    if (_request != null ||
        (confirm
            ? reviewed == null
            : open?.outcome != ApplicantStatusOutcome.open)) {
      return;
    }
    final session = widget.runtime.session;
    final account = session.generation;
    final epoch = session.protectedReadEpoch;
    final request = CancelToken();
    bool current() =>
        mounted &&
        identical(_request, request) &&
        !request.isCancelled &&
        session.phase == SessionPhase.signedIn &&
        !session.protectedReadsSuspended &&
        session.generation == account &&
        session.protectedReadEpoch == epoch;
    setState(() {
      _request = request;
      _checkingCancellation = true;
      _result = null;
      _problem = null;
      _cancellation = null;
      _cancellationNotice = null;
    });
    // This deadline is only for the read-only review. A confirmation may
    // already have been sent and must use its existing receipt handling.
    Timer? reviewDeadline;
    if (!confirm) {
      reviewDeadline = Timer(const Duration(seconds: 25), () {
        if (!current()) return;
        setState(() {
          _request = null;
          _reviewDeadline = null;
          _checkingCancellation = false;
          _cancellationNotice =
              'Cancellation review timed out. Check current status before reviewing again.';
        });
        request.cancel();
      });
      _reviewDeadline = reviewDeadline;
    }
    ReviewedApplicantCancellation? next;
    String? notice;
    _StatusProblem? signIn;
    try {
      final directory = widget.runtime.directory;
      if (confirm) {
        await directory.confirmApplicantCancellation(
          widget.address,
          reviewed!,
          cancel: request,
        );
        notice =
            'Cancellation was accepted. Check current status to verify the recorded outcome.';
      } else {
        next = await directory.reviewApplicantCancellation(
          widget.address,
          open!,
          cancel: request,
        );
      }
    } on ApplicantCancellationFailure catch (failure) {
      if (failure.issue == ApplicantCancellationIssue.signInRequired) {
        signIn = _StatusProblem.signIn;
        if (confirm && failure.beforeSubmit) {
          notice = 'This attempt did not send a cancellation request.';
        }
      } else if (confirm && failure.beforeSubmit) {
        notice =
            'This attempt did not send a cancellation request. Check current status before reviewing again.';
      } else {
        notice = switch (failure.issue) {
          ApplicantCancellationIssue.unavailable =>
            'Cancellation is unavailable for this application. Check current status.',
          ApplicantCancellationIssue.stale =>
            'The application has changed. Check current status before reviewing again.',
          ApplicantCancellationIssue.notSent =>
            'Cancellation could not be submitted. Check current status before reviewing again.',
          ApplicantCancellationIssue.unconfirmed =>
            'Cancellation could not be confirmed. Check current status before taking another action.',
          ApplicantCancellationIssue.signInRequired => null,
        };
      }
    } catch (_) {
      notice = confirm
          ? 'Cancellation could not be confirmed. Check current status before taking another action.'
          : 'Cancellation could not be reviewed. Check current status.';
    } finally {
      if (reviewDeadline != null) {
        reviewDeadline.cancel();
        if (identical(_reviewDeadline, reviewDeadline)) _reviewDeadline = null;
      }
    }
    if (!current()) return;
    setState(() {
      _request = null;
      _checkingCancellation = false;
      _cancellation = next;
      _cancellationNotice = notice;
      _problem = signIn;
    });
  }

  @override
  void dispose() {
    _statusDeadline?.cancel();
    _reviewDeadline?.cancel();
    _request?.cancel();
    _result = null;
    _cancellation = null;
    _cancellationNotice = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final problem = _problem;
    final pending = _request != null;
    final inReview = _cancellation != null;
    return _ApplicantFrame(
      back: widget.address.publicPreview,
      onSignOut: widget.runtime.session.signOut,
      children: [
        const Text(
          'Check only the application you submitted for this exact form.',
        ),
        if (pending)
          CircularProgressIndicator(
            semanticsLabel: _checkingCancellation
                ? 'Checking cancellation'
                : 'Checking application status',
          ),
        if (_cancellationNotice case final notice?)
          Semantics(liveRegion: true, child: Text(notice)),
        if (problem != null)
          Semantics(
            liveRegion: true,
            child: Text(switch (problem) {
              _StatusProblem.exactUnavailable =>
                'No application status is available for this form and account.',
              _StatusProblem.requestFailed =>
                'The application status could not be checked. Try again.',
              _StatusProblem.signIn =>
                'This sign-in is no longer accepted. Sign out and sign back in with the original account.',
            }),
          ),
        if (result != null) ...[
          Semantics(
            liveRegion: true,
            header: true,
            child: Text(
              result.outcome.label,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          Text('Submitted (recorded timestamp): ${result.submittedAt}'),
          if (result.outcome == ApplicantStatusOutcome.admitted)
            const Text('Approval is not confirmation of enrollment.'),
        ],
        if (result?.outcome == ApplicantStatusOutcome.open)
          OutlinedButton(
            onPressed: () => _applicantCancellation(confirm: false),
            child: const Text('Review application cancellation'),
          ),
        if (inReview) ...[
          Semantics(
            header: true,
            child: Text(
              'Cancel this application?',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          const Text(
            'Cancellation is final for this application. The school retains the original submission and its records. This does not withdraw a learner or change enrollment.',
          ),
          FilledButton(
            onPressed: () => _applicantCancellation(confirm: true),
            child: const Text('Confirm application cancellation'),
          ),
          OutlinedButton(
            onPressed: () => setState(() => _cancellation = null),
            child: const Text('Back without cancelling'),
          ),
        ] else
          FilledButton(
            onPressed: pending || problem == _StatusProblem.signIn
                ? null
                : _check,
            child: Text(
              result != null
                  ? 'Refresh status'
                  : _cancellationNotice != null
                  ? 'Check current status'
                  : 'Check my application',
            ),
          ),
      ],
    );
  }
}

class _ApplicantFrame extends StatelessWidget {
  const _ApplicantFrame({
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
      title: const Text('Application status'),
      leading: IconButton(
        tooltip: 'Back to admissions',
        onPressed: () => context.go(back),
        icon: const BackButtonIcon(),
      ),
      actions: [
        if (onSignOut case final action?)
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout_outlined),
            onPressed: action,
          ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              for (final child in children)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: child,
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

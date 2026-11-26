import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/workspace_session.dart';
import '../data/workspace_providers.dart';
import 'workspace_capture.dart';

/// Protects the workspace route's Flutter content while the app is inactive.
class WorkspaceLifecycle extends ConsumerWidget {
  const WorkspaceLifecycle({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(workspaceProvider)?.session;
    if (session == null) return child;
    final capture = ref.watch(workspaceCaptureProvider);
    return _ProtectedWorkspace(
      key: ValueKey((session, capture)),
      capture: capture,
      session: session,
      child: child,
    );
  }
}

class _ProtectedWorkspace extends StatefulWidget {
  const _ProtectedWorkspace({
    required this.session,
    required this.capture,
    required this.child,
    super.key,
  });

  final WorkspaceSession session;
  final WorkspaceCaptureCoordinator? capture;
  final Widget child;

  @override
  State<_ProtectedWorkspace> createState() => _ProtectedWorkspaceState();
}

class _ProtectedWorkspaceState extends State<_ProtectedWorkspace> {
  late final AppLifecycleListener _lifecycle;
  late final Object? _captureOwner;
  late bool _captureReady;
  bool _captureFailed = false;
  int _captureAttempt = 0;
  late bool _foreground;
  bool _revalidate = false;
  bool _restoreFailed = false;
  bool _working = false;
  int? _blockedEpoch;
  int _viewEpoch = 0;

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    _captureOwner = widget.capture?.claim();
    _captureReady = _captureOwner == null;
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    if (!_foreground || widget.session.protectedReadsSuspended) {
      _mask();
    }
    if (_foreground && (!_captureReady || _blockedEpoch != null)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_prepareForeground());
      });
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    final owner = _captureOwner;
    if (owner != null) widget.capture?.release(owner);
    super.dispose();
  }

  void _mask() {
    final session = widget.session;
    // AppAuth changes the phase to loading before opening its system browser.
    // A fresh login or logout does not need an additional token exchange.
    _revalidate = session.phase == SessionPhase.signedIn;
    _blockedEpoch = session.suspendProtectedReads();
    _restoreFailed = false;
    _working = false;
    _viewEpoch++;
  }

  void _onLifecycle(AppLifecycleState next) {
    final foreground = next == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    setState(() {
      _foreground = foreground;
      if (!foreground) {
        _captureAttempt++;
        _captureReady = _captureOwner == null;
        _captureFailed = false;
        _mask();
      }
    });
    if (foreground) unawaited(_prepareForeground());
  }

  Future<void> _prepareForeground() async {
    if (!_foreground) return;
    final capture = widget.capture;
    final owner = _captureOwner;
    if (_captureReady || capture == null || owner == null) {
      await _resume();
      return;
    }
    final attempt = ++_captureAttempt;
    bool current() => mounted && _foreground && attempt == _captureAttempt;
    setState(() => _captureFailed = false);
    try {
      await capture.arm(owner);
      if (!current()) return;
      await capture.foregroundReady(owner);
      if (!current()) return;
      setState(() => _captureReady = true);
    } catch (_) {
      if (current()) setState(() => _captureFailed = true);
      return;
    }
    await _resume();
  }

  Future<void> _resume() async {
    final epoch = _blockedEpoch;
    if (!_foreground || !_captureReady || epoch == null || _working) return;
    setState(() {
      _working = true;
      _restoreFailed = false;
    });
    try {
      await widget.session.resumeProtectedReads(epoch, revalidate: _revalidate);
      if (!mounted || !_foreground || _blockedEpoch != epoch) return;
      setState(() {
        _blockedEpoch = null;
        _working = false;
      });
    } catch (_) {
      if (!mounted || !_foreground || _blockedEpoch != epoch) return;
      setState(() {
        _restoreFailed = true;
        _working = false;
      });
    }
  }

  Future<void> _signOut() async {
    if (_working) return;
    setState(() {
      _working = true;
      _restoreFailed = false;
    });
    await widget.session.signOut();
    if (!mounted || !_foreground) return;
    setState(() {
      _revalidate = false;
      _working = false;
    });
    await _resume();
  }

  @override
  Widget build(BuildContext context) {
    if (_foreground && _captureReady && _blockedEpoch == null) {
      // Always rebuild fresh, even if inactive+resumed occurred between frames.
      // The private picker then reloads server-authorized school memberships.
      return KeyedSubtree(key: ValueKey(_viewEpoch), child: widget.child);
    }
    final message = !_foreground
        ? 'Workspace hidden'
        : _captureFailed
        ? 'Could not protect the private workspace'
        : !_captureReady
        ? 'Preparing workspace protection'
        : _restoreFailed
        ? 'Could not verify current access'
        : 'Verifying current access';
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Semantics(
              liveRegion: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.lock_outline, size: 40),
                  const SizedBox(height: 16),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (_captureFailed) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'Private school information remains hidden.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton(
                          onPressed: _prepareForeground,
                          child: const Text('Retry protection'),
                        ),
                        OutlinedButton(
                          onPressed: () => context.go('/'),
                          child: const Text('Back to school search'),
                        ),
                      ],
                    ),
                  ] else if (_captureReady && _restoreFailed) ...[
                    const SizedBox(height: 8),
                    const Text(
                      'Private school information remains hidden.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton(
                          onPressed: _resume,
                          child: const Text('Try again'),
                        ),
                        OutlinedButton(
                          onPressed: _signOut,
                          child: const Text('Sign out'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

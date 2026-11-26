import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/workspace_session.dart';
import '../data/workspace_providers.dart';

/// Protects the workspace route's Flutter content while the app is inactive.
class WorkspaceLifecycle extends ConsumerWidget {
  const WorkspaceLifecycle({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(workspaceProvider)?.session;
    if (session == null) return child;
    return _ProtectedWorkspace(
      key: ObjectKey(session),
      session: session,
      child: child,
    );
  }
}

class _ProtectedWorkspace extends StatefulWidget {
  const _ProtectedWorkspace({
    required this.session,
    required this.child,
    super.key,
  });

  final WorkspaceSession session;
  final Widget child;

  @override
  State<_ProtectedWorkspace> createState() => _ProtectedWorkspaceState();
}

class _ProtectedWorkspaceState extends State<_ProtectedWorkspace> {
  late final AppLifecycleListener _lifecycle;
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
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    if (!_foreground) {
      _mask();
    } else if (widget.session.protectedReadsSuspended) {
      // A previous workspace route might have been removed while suspended.
      _mask();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_resume());
      });
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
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
      if (!foreground) _mask();
    });
    if (foreground) unawaited(_resume());
  }

  Future<void> _resume() async {
    final epoch = _blockedEpoch;
    if (!_foreground || epoch == null || _working) return;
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
    if (_foreground && _blockedEpoch == null) {
      // Always rebuild fresh, even if inactive+resumed occurred between frames.
      // The private picker then reloads server-authorized school memberships.
      return KeyedSubtree(key: ValueKey(_viewEpoch), child: widget.child);
    }
    final message = !_foreground
        ? 'Workspace hidden'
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
                  if (_restoreFailed) ...[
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

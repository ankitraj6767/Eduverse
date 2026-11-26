import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum WorkspaceCaptureCommand { arm, foregroundReady, disarm }

typedef WorkspaceCaptureSend = Future<void> Function(WorkspaceCaptureCommand);

const workspaceCaptureChannel = MethodChannel('eduverse/workspace_capture');

Future<void> sendNativeWorkspaceCapture(WorkspaceCaptureCommand command) async {
  final acknowledged = await workspaceCaptureChannel
      .invokeMethod<bool>(command.name)
      .timeout(const Duration(seconds: 4));
  if (acknowledged != true) throw const WorkspaceCaptureUnavailable();
}

class WorkspaceCaptureUnavailable implements Exception {
  const WorkspaceCaptureUnavailable();
}

final workspaceCaptureProvider = Provider<WorkspaceCaptureCoordinator?>((ref) {
  // The private runtime itself is Android/iOS-only. Non-mobile Flutter tests
  // may inject a simulated adapter, but mobile never falls back to a no-op.
  if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return null;
  final coordinator = WorkspaceCaptureCoordinator(
    send: sendNativeWorkspaceCapture,
    safeFrame: _waitForRasterizedFrame,
  );
  ref.onDispose(coordinator.dispose);
  return coordinator;
});

/// Releases the native cover only after the engine reports a frame rendered
/// at or after the callback in which the new safe UI is built.
Future<void> _waitForRasterizedFrame() async {
  final binding = SchedulerBinding.instance;
  final rasterized = Completer<void>();
  int? safeFrame;
  void onTimings(List<FrameTiming> timings) {
    final threshold = safeFrame;
    if (threshold != null &&
        threshold >= 0 &&
        !rasterized.isCompleted &&
        timings.any((frame) => frame.frameNumber >= threshold)) {
      rasterized.complete();
    }
  }

  binding.addTimingsCallback(onTimings);
  final callback = binding.scheduleFrameCallback((_) {
    safeFrame = binding.platformDispatcher.frameData.frameNumber;
  });
  try {
    await rasterized.future.timeout(const Duration(seconds: 4));
  } finally {
    binding.cancelFrameCallbackWithId(callback);
    binding.removeTimingsCallback(onTimings);
  }
}

/// Serializes native commands, so an outgoing route cannot lower protection
/// beneath a new route on the same Flutter activity/scene.
class WorkspaceCaptureCoordinator with WidgetsBindingObserver {
  WorkspaceCaptureCoordinator({required this.send, required this.safeFrame}) {
    final binding = WidgetsBinding.instance;
    final state = binding.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    binding.addObserver(this);
  }

  final WorkspaceCaptureSend send;
  final Future<void> Function() safeFrame;
  final _owners = <Object>{};
  Future<void> _commands = Future.value();
  late bool _foreground;
  bool _maybeArmed = false;
  bool _disposed = false;
  bool _releasePending = false;

  Object claim() {
    final owner = Object();
    _owners.add(owner);
    return owner;
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _commands.then((_) => action());
    _commands = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  void _requireOwner(Object owner) {
    if (_disposed || !_owners.contains(owner)) {
      throw const WorkspaceCaptureUnavailable();
    }
  }

  Future<void> arm(Object owner) => _enqueue(() async {
    _requireOwner(owner);
    // An error/lost reply may still leave the native setting armed.
    _maybeArmed = true;
    await send(WorkspaceCaptureCommand.arm);
  });

  Future<void> foregroundReady(Object owner) async {
    _requireOwner(owner);
    if (!_foreground) throw const WorkspaceCaptureUnavailable();
    await safeFrame();
    await _enqueue(() async {
      _requireOwner(owner);
      if (!_foreground) throw const WorkspaceCaptureUnavailable();
      await send(WorkspaceCaptureCommand.foregroundReady);
    });
  }

  void release(Object owner) {
    _owners.remove(owner);
    _schedulePublicRelease();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) _schedulePublicRelease();
  }

  void _schedulePublicRelease() {
    if (_disposed ||
        !_maybeArmed ||
        !_foreground ||
        _owners.isNotEmpty ||
        _releasePending) {
      return;
    }
    _releasePending = true;
    unawaited(_publicRelease());
  }

  Future<void> _publicRelease() async {
    var completed = false;
    try {
      await safeFrame();
      await _enqueue(() async {
        if (_disposed || !_foreground || _owners.isNotEmpty || !_maybeArmed) {
          return;
        }
        await send(WorkspaceCaptureCommand.disarm);
        _maybeArmed = false;
      });
      completed = true;
    } catch (_) {
      // Preserve native protection on unavailable or incomplete transitions.
      // The next foreground transition can retry with a proven public frame.
    } finally {
      _releasePending = false;
      if (completed) _schedulePublicRelease();
    }
  }

  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _owners.clear();
  }
}

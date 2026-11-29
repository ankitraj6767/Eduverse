import 'dart:async' show unawaited;

import 'package:dio/dio.dart';

/// A malformed body may abort its transport but must not cancel the caller's
/// status action. The caller can still retire an in-flight read.
Future<T> withApplicantStatusTransport<T>(
  CancelToken? caller,
  Future<T> Function(CancelToken) read,
) async {
  final transport = CancelToken();
  CancelToken? pending = transport;
  if (caller != null) {
    if (caller.isCancelled) {
      transport.cancel();
    } else {
      unawaited(
        caller.whenCancel.then((_) {
          final request = pending;
          if (request != null && !request.isCancelled) request.cancel();
        }),
      );
    }
  }
  try {
    return await read(transport);
  } finally {
    pending = null;
  }
}

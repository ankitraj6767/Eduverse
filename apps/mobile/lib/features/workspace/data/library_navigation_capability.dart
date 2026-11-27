import 'dart:convert';

import 'package:dio/dio.dart';

import '../auth/workspace_session.dart';
import 'school_directory.dart';

/// Presentation-only opt-in signal. This is not a catalogue, loan or
/// reservation access proof and cannot be supplied to their data methods.
final class LibraryNavigationAvailability {
  const LibraryNavigationAvailability._(
    this._owner,
    this._school,
    this._account,
    this._foreground,
    this._cancel,
  );

  final LibraryNavigationCapabilityGateway _owner;
  final SchoolMembership _school;
  final int _account;
  final int _foreground;
  final CancelToken _cancel;
}

/// Reads just the existing member-library capability. This gateway never
/// reads books, children, circulation, configuration or admin permissions.
final class LibraryNavigationCapabilityGateway {
  LibraryNavigationCapabilityGateway(this._dio, this._session);

  final Dio _dio;
  final WorkspaceSession _session;
  static const _maxBytes = 192;

  // The only supported object has one quoted key and one literal true. The
  // complete anchored match cannot admit duplicates, other fields, nested
  // values or trailing data. Decode the key to recognize valid JSON escapes.
  static final _enabled = RegExp(
    r'^[ \r\n\t]*\{[ \r\n\t]*("(?:[^"\\\x00-\x1f]|\\.)*")[ \r\n\t]*:[ \r\n\t]*true[ \r\n\t]*\}[ \r\n\t]*$',
  );

  bool _active(int account, int foreground, CancelToken cancel) =>
      !cancel.isCancelled &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      account == _session.generation &&
      foreground == _session.protectedReadEpoch;

  /// Later UI must use the currently selected membership, not a school ID
  /// saved by an earlier check. Replacing even the same school membership
  /// object requires a new check. Availability is not live revocation proof.
  bool canShow(
    SchoolMembership selectedSchool,
    LibraryNavigationAvailability? availability,
  ) =>
      availability != null &&
      identical(availability._owner, this) &&
      identical(availability._school, selectedSchool) &&
      _active(
        availability._account,
        availability._foreground,
        availability._cancel,
      );

  Future<LibraryNavigationAvailability?> check(
    SchoolMembership selectedSchool, {
    required CancelToken cancel,
  }) async {
    final account = _session.generation;
    final foreground = _session.protectedReadEpoch;
    if (!_active(account, foreground, cancel)) return null;

    try {
      final lease = await _session.access();
      bool current() =>
          _active(account, foreground, cancel) && _session.isCurrent(lease);
      if (!current()) return null;
      final response = await _dio.get<ResponseBody>(
        '/api/v1/schools/${selectedSchool.id}/my-library/capability',
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          receiveDataWhenStatusError: false,
          followRedirects: false,
          validateStatus: (status) => status == 200,
          headers: {
            'Accept': 'application/json',
            'Authorization': 'Bearer ${lease.token}',
            'Cache-Control': 'no-store',
          },
        ),
      );
      final body = response.data;
      if (body == null) return null;
      final bytes = <int>[];
      await for (final chunk in body.stream) {
        if (!current() || chunk.length > _maxBytes - bytes.length) {
          if (!cancel.isCancelled) cancel.cancel();
          return null;
        }
        bytes.addAll(chunk);
      }
      if (!current()) return null;
      final raw = utf8.decode(bytes);
      final match = _enabled.firstMatch(raw);
      if (match == null ||
          match.end != raw.length ||
          jsonDecode(match.group(1)!) != 'enabled') {
        return null;
      }
      return LibraryNavigationAvailability._(
        this,
        selectedSchool,
        account,
        foreground,
        cancel,
      );
    } catch (_) {
      // Never retry, promote unknown to enabled, or probe a different route.
      return null;
    }
  }
}

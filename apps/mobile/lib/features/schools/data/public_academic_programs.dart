import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/school_brand.dart';
import 'public_school_transport.dart';

typedef PublishedProgramEntry = ({String title, String summary});
typedef PublishedProgramBlock = ({
  String kind,
  String heading,
  String? body,
  List<PublishedProgramEntry> items,
});

final class PublishedAcademicPrograms {
  const PublishedAcademicPrograms._(this.title, this.blocks);

  final String title;
  final List<PublishedProgramBlock> blocks;
}

final class DioPublicAcademicProgramsRepository {
  const DioPublicAcademicProgramsRepository(this._dio);

  final Dio _dio;
  static const _limit = 32 * 1024;

  Future<PublishedAcademicPrograms> read(
    SchoolSlug slug, {
    required CancelToken cancelToken,
  }) async {
    try {
      final response = await _dio.get<ResponseBody>(
        '/api/v1/public/schools/${slug.value}/academic-programs',
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          receiveDataWhenStatusError: false,
          followRedirects: false,
          validateStatus: (status) => status == 200,
          headers: {'Accept': 'application/json', 'Cache-Control': 'no-store'},
        ),
      );
      final body = response.data;
      final media = _singleHeader(response.headers, 'content-type')?.trim() ?? '';
      final length = _singleHeader(response.headers, 'content-length');
      final size = length == null ? null : int.tryParse(length);
      if (body == null ||
          _singleHeader(response.headers, 'cache-control')?.trim().toLowerCase() !=
              'no-store' ||
          response.headers['content-range'] != null ||
          !_jsonType.hasMatch(media) ||
          (length != null &&
              (!_decimalLength.hasMatch(length) ||
                  size == null ||
                  size > _limit))) {
        cancelToken.cancel();
        throw _invalidPrograms;
      }
      final bytes = <int>[];
      await for (final chunk in body.stream) {
        if (cancelToken.isCancelled) throw cancelToken.cancelError!;
        if (chunk.length > _limit - bytes.length) {
          cancelToken.cancel();
          throw _invalidPrograms;
        }
        bytes.addAll(chunk);
      }
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
      if (size != null &&
          response.headers['content-encoding'] == null &&
          bytes.length != size) {
        throw _invalidPrograms;
      }
      return _ProgramsJson(
        utf8.decode(bytes, allowMalformed: false),
      ).read(slug);
    } on SchoolFailure {
      if (!cancelToken.isCancelled) cancelToken.cancel();
      rethrow;
    } on FormatException {
      if (!cancelToken.isCancelled) cancelToken.cancel();
      throw _invalidPrograms;
    } on DioException catch (error) {
      if (error.type == DioExceptionType.cancel) rethrow;
      if (error.response?.statusCode == 404) {
        throw const SchoolFailure(SchoolFailureKind.notFound);
      }
      throw const SchoolFailure(SchoolFailureKind.unavailable);
    }
  }
}

final publishedAcademicProgramsProvider = FutureProvider.autoDispose
    .family<PublishedAcademicPrograms, SchoolSlug>((ref, slug) {
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      return DioPublicAcademicProgramsRepository(
        ref.watch(publicSchoolDioProvider),
      ).read(slug, cancelToken: cancel);
    }, retry: (_, _) => null);

String? _singleHeader(Headers headers, String name) {
  final values = headers[name];
  if (values == null) return null;
  if (values.length != 1) throw _invalidPrograms;
  return values.single;
}

const _invalidPrograms = SchoolFailure(SchoolFailureKind.invalidResponse);
final _jsonType = RegExp(
  r'^application/json(?:\s*;\s*charset\s*=\s*(?:utf-8|"utf-8"))?$',
  caseSensitive: false,
);
final _decimalLength = RegExp(r'^\d{1,5}$');
final _controls = RegExp(r'[<>@\p{Cc}\p{Cf}\p{Cs}\p{Zl}\p{Zp}]', unicode: true);

// Keep the wire order and reject duplicate fields (including escaped keys).
// Accepted text is rendered only as plain text, never markup or links.
final class _ProgramsJson {
  _ProgramsJson(this._text);

  final String _text;
  int _at = 0;

  PublishedAcademicPrograms read(SchoolSlug slug) {
    final value = _object(
      3,
      (key) => switch (key) {
        'slug' => _string(),
        'title' => _plain(100),
        'blocks' => _array(3, _block),
        _ => throw _invalidPrograms,
      },
    );
    _skip();
    final title = value['title'];
    final blocks = value['blocks'];
    if (_at != _text.length ||
        value['slug'] != slug.value ||
        title is! String ||
        blocks is! List<PublishedProgramBlock> ||
        blocks.map((block) => block.kind).toSet().length != blocks.length ||
        !blocks.any((block) => block.kind == 'PROGRAMS')) {
      throw _invalidPrograms;
    }
    return PublishedAcademicPrograms._(title, List.unmodifiable(blocks));
  }

  PublishedProgramBlock _block() {
    final value = _object(
      3,
      (key) => switch (key) {
        'kind' => _string(),
        'heading' => _plain(100),
        'body' => _plain(480),
        'items' => _array(6, _entry),
        _ => throw _invalidPrograms,
      },
    );
    final heading = value['heading'];
    if (heading is! String) throw _invalidPrograms;
    return switch ((value['kind'], value['body'], value['items'])) {
      (final String kind, final String body, null)
          when kind == 'OVERVIEW' || kind == 'LEARNING_APPROACH' =>
        (kind: kind, heading: heading, body: body, items: const <PublishedProgramEntry>[]),
      ('PROGRAMS', null, final List<PublishedProgramEntry> items)
          when items.isNotEmpty &&
              items.map((entry) => entry.title.toLowerCase()).toSet().length ==
                  items.length =>
        (
          kind: 'PROGRAMS',
          heading: heading,
          body: null,
          items: List.unmodifiable(items),
        ),
      _ => throw _invalidPrograms,
    };
  }

  PublishedProgramEntry _entry() {
    final fields = _object(
      2,
      (key) => switch (key) {
        'title' => _plain(100),
        'summary' => _plain(250),
        _ => throw _invalidPrograms,
      },
    );
    final title = fields['title'];
    final summary = fields['summary'];
    if (title is! String || summary is! String) throw _invalidPrograms;
    return (title: title, summary: summary);
  }

  Map<String, Object> _object(int size, Object Function(String) readField) {
    _require(0x7b);
    final fields = <String, Object>{};
    for (var i = 0; i < size; i++) {
      if (i > 0) _require(0x2c);
      final key = _string();
      if (fields.containsKey(key)) throw _invalidPrograms;
      _require(0x3a);
      fields[key] = readField(key);
    }
    _require(0x7d);
    return fields;
  }

  List<T> _array<T>(int limit, T Function() read) {
    _require(0x5b);
    final rows = <T>[];
    if (!_take(0x5d)) {
      do {
        if (rows.length == limit) throw _invalidPrograms;
        rows.add(read());
      } while (_take(0x2c));
      _require(0x5d);
    }
    return rows;
  }

  String _plain(int limit) {
    final value = _string();
    if (value.length > 2 * limit ||
        value.runes.length > limit ||
        value.trim().isEmpty ||
        _controls.hasMatch(value)) {
      throw _invalidPrograms;
    }
    return value;
  }

  String _string() {
    _skip();
    final start = _at;
    _require(0x22);
    while (_at < _text.length) {
      final char = _text.codeUnitAt(_at++);
      if (char == 0x22) {
        final decoded = jsonDecode(_text.substring(start, _at));
        if (decoded is String) return decoded;
        throw _invalidPrograms;
      }
      if (char == 0x5c) _at++;
    }
    throw _invalidPrograms;
  }

  bool _take(int token) {
    _skip();
    if (_at == _text.length || _text.codeUnitAt(_at) != token) return false;
    _at++;
    return true;
  }

  void _require(int token) {
    if (!_take(token)) throw _invalidPrograms;
  }

  void _skip() {
    while (_at < _text.length) {
      final char = _text.codeUnitAt(_at);
      if (char != 0x20 && char != 0x09 && char != 0x0a && char != 0x0d) return;
      _at++;
    }
  }
}

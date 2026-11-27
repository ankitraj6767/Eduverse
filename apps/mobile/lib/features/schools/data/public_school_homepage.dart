import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/school_brand.dart';
import 'public_school_transport.dart';

enum PublishedSchoolBlockKind { about, admissions, faq }

typedef PublishedSchoolFaq = ({String question, String answer});

final class PublishedSchoolBlock {
  const PublishedSchoolBlock._(
    this.kind,
    this.heading,
    this.body,
    this.entries,
  );

  final PublishedSchoolBlockKind kind;
  final String heading;
  final String? body;
  final List<PublishedSchoolFaq> entries;
}

final class DioPublicSchoolHomepageRepository {
  const DioPublicSchoolHomepageRepository(this._dio);

  final Dio _dio;
  static const _limit = 32 * 1024;

  Future<List<PublishedSchoolBlock>> read(
    SchoolSlug slug, {
    required CancelToken cancelToken,
  }) async {
    try {
      final response = await _dio.get<ResponseBody>(
        '/api/v1/public/schools/${slug.value}/homepage',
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
      if (body == null) throw _invalidHomepage;
      final bytes = <int>[];
      await for (final chunk in body.stream) {
        if (cancelToken.isCancelled) throw cancelToken.cancelError!;
        if (chunk.length > _limit - bytes.length) {
          cancelToken.cancel();
          throw _invalidHomepage;
        }
        bytes.addAll(chunk);
      }
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
      return _HomepageJson(
        utf8.decode(bytes, allowMalformed: false),
      ).read(slug);
    } on FormatException {
      throw _invalidHomepage;
    } on DioException catch (error) {
      if (error.type == DioExceptionType.cancel) rethrow;
      if (error.response?.statusCode == 404) {
        throw const SchoolFailure(SchoolFailureKind.notFound);
      }
      throw const SchoolFailure(SchoolFailureKind.unavailable);
    }
  }
}

final publishedSchoolHomepageProvider = FutureProvider.autoDispose
    .family<List<PublishedSchoolBlock>, SchoolSlug>((ref, slug) {
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      return DioPublicSchoolHomepageRepository(
        ref.watch(publicSchoolDioProvider),
      ).read(slug, cancelToken: cancel);
    }, retry: (_, _) => null);

const _invalidHomepage = SchoolFailure(SchoolFailureKind.invalidResponse);
final _controls = RegExp(
  r'[<>\u0000-\u001f\u007f-\u009f\p{Cf}\p{Zl}\p{Zp}]',
  unicode: true,
);
// Match Java String.strip() and the web parser, preserving no-break spaces.
final _edgeSpaces = RegExp(
  r'^[ \u1680\u2000-\u2006\u2008-\u200a\u205f\u3000]+|'
  r'[ \u1680\u2000-\u2006\u2008-\u200a\u205f\u3000]+$',
  unicode: true,
);
// The same prohibited contact/link forms as the publication API. Clients
// still render every accepted value as opaque plain text, never as a link.
final _link = RegExp(
  r'(?:[a-z][a-z0-9+.-]*:\s*//|(?:javascript|data|mailto|tel|sms|http|https):|'
  r'\bwww\.|(?<!:)/{2}\s*[a-z0-9]|'
  r'\b[a-z0-9-]+(?:\.[a-z0-9-]+)*\.(?:[a-z]{2,24}|xn--[a-z0-9-]+)(?:\b|/)|'
  r'[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,})',
  caseSensitive: false,
);

// Only the fixed public grammar is accepted. Decode individual string
// tokens, not whole maps, so escaped and literal duplicate keys both fail.
final class _HomepageJson {
  _HomepageJson(this._text);

  final String _text;
  int _at = 0;

  List<PublishedSchoolBlock> read(SchoolSlug slug) {
    final value = _object(
      2,
      (key) => switch (key) {
        'slug' => _string(),
        'blocks' => _array(3, _block),
        _ => throw _invalidHomepage,
      },
    );
    _skip();
    final blocks = value['blocks'];
    if (_at != _text.length ||
        value['slug'] != slug.value ||
        blocks is! List<PublishedSchoolBlock> ||
        blocks.map((block) => block.kind).toSet().length != blocks.length) {
      throw _invalidHomepage;
    }
    return List.unmodifiable(blocks);
  }

  PublishedSchoolBlock _block() {
    final value = _object(
      3,
      (key) => switch (key) {
        'kind' => _string(),
        'heading' => _plain(100),
        'body' => _plain(600),
        'entries' => _array(6, _faq),
        _ => throw _invalidHomepage,
      },
    );
    final heading = value['heading'];
    if (heading is! String) throw _invalidHomepage;
    return switch ((value['kind'], value['body'], value['entries'])) {
      ('ABOUT', final String body, null) => PublishedSchoolBlock._(
        PublishedSchoolBlockKind.about,
        heading,
        body,
        const [],
      ),
      ('ADMISSIONS', final String body, null) => PublishedSchoolBlock._(
        PublishedSchoolBlockKind.admissions,
        heading,
        body,
        const [],
      ),
      ('FAQ', null, final List<PublishedSchoolFaq> entries)
          when entries.isNotEmpty =>
        PublishedSchoolBlock._(
          PublishedSchoolBlockKind.faq,
          heading,
          null,
          List.unmodifiable(entries),
        ),
      _ => throw _invalidHomepage,
    };
  }

  PublishedSchoolFaq _faq() {
    final values = _object(
      2,
      (key) => switch (key) {
        'question' => _plain(120),
        'answer' => _plain(400),
        _ => throw _invalidHomepage,
      },
    );
    final question = values['question'];
    final answer = values['answer'];
    if (question is! String || answer is! String) throw _invalidHomepage;
    return (question: question, answer: answer);
  }

  Map<String, Object> _object(int size, Object Function(String) readField) {
    _require(0x7b);
    final fields = <String, Object>{};
    for (var i = 0; i < size; i++) {
      if (i > 0) _require(0x2c);
      final key = _string();
      if (fields.containsKey(key)) throw _invalidHomepage;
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
        if (rows.length == limit) throw _invalidHomepage;
        rows.add(read());
      } while (_take(0x2c));
      _require(0x5d);
    }
    return rows;
  }

  String _plain(int limit) {
    final value = _string();
    if (value.length > limit ||
        _controls.hasMatch(value) ||
        _link.hasMatch(value)) {
      throw _invalidHomepage;
    }
    final clean = value.replaceAll(_edgeSpaces, '');
    if (clean.isEmpty) throw _invalidHomepage;
    return clean;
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
        throw _invalidHomepage;
      }
      if (char == 0x5c) _at++;
    }
    throw _invalidHomepage;
  }

  bool _take(int token) {
    _skip();
    if (_at == _text.length || _text.codeUnitAt(_at) != token) return false;
    _at++;
    return true;
  }

  void _require(int token) {
    if (!_take(token)) throw _invalidHomepage;
  }

  void _skip() {
    while (_at < _text.length) {
      final char = _text.codeUnitAt(_at);
      if (char != 0x20 && char != 0x09 && char != 0x0a && char != 0x0d) return;
      _at++;
    }
  }
}

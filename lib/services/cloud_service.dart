import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../models/cloud_book.dart';
import 'api_config.dart';
import 'auth_service.dart';
import 'storage_service.dart';

class CloudService {
  CloudService({
    AuthService? authService,
    StorageService? storageService,
    String? baseUrl,
  })  : baseUrl = ApiConfig.normalizeBaseUrl(baseUrl ?? ApiConfig.rawBaseUrl),
        _authService = authService ?? AuthService(baseUrl: baseUrl),
        _storageService = storageService ?? StorageService();

  final AuthService _authService;
  final StorageService _storageService;
  final String baseUrl;

  Future<List<CloudBook>> fetchBooks({
    required Set<String> localTitles,
    required Map<String, int> localIdsByTitle,
  }) async {
    final response = await _request('GET', '/api/books');
    final body = await response.transform(utf8.decoder).join();
    final json = _decodeObject(body);
    if (json['success'] != true || json['data'] is! List) {
      throw CloudException(_messageFrom(json) ?? '云端书籍加载失败');
    }

    return (json['data'] as List).whereType<Map>().map((item) {
      final book = CloudBook.fromJson(Map<String, dynamic>.from(item));
      final localBookId = localIdsByTitle[book.title];
      return book.copyWith(
        downloaded: book.downloaded || localTitles.contains(book.title),
        localBookId: localBookId,
      );
    }).toList();
  }

  Future<File> downloadBook(CloudBook book) async {
    final response = await _request(
      'GET',
      '/api/books/${book.id}/download',
      accept: 'application/epub+zip, application/octet-stream, */*',
    );
    final contentDisposition = response.headers.value('content-disposition');
    final fallbackName = '${book.title}.epub';
    final fileName =
        _fileNameFromDisposition(contentDisposition) ?? fallbackName;
    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]+'), '_');
    final bytes = await _readResponseBytes(response);

    if (!_looksLikeZip(bytes)) {
      throw CloudException(_messageFromDownloadBytes(bytes));
    }

    final target = File(
      p.join(
        (await _storageService.booksDir).path,
        'cloud_${book.id}_${DateTime.now().millisecondsSinceEpoch}_$safeName',
      ),
    );
    await target.writeAsBytes(bytes, flush: true);
    return target;
  }

  Future<HttpClientResponse> _request(
    String method,
    String path, {
    String accept = 'application/json',
  }) async {
    final session = await _authService.loadSession();
    if (session == null) {
      throw const AuthRequiredException('请先登录');
    }

    final client = HttpClient();
    try {
      final request = await client.openUrl(method, Uri.parse('$baseUrl$path'));
      request.headers.set(
        HttpHeaders.authorizationHeader,
        session.fullToken.startsWith('Bearer ')
            ? session.fullToken
            : 'Bearer ${session.fullToken}',
      );
      request.headers.set(HttpHeaders.acceptHeader, accept);
      final response = await request.close();
      if (response.statusCode == 401 ||
          response.statusCode == 403 ||
          response.statusCode >= 500) {
        await _authService.logout();
        throw const AuthRequiredException('登录已失效，请重新登录');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final body = await response.transform(utf8.decoder).join();
        final json = _decodeObject(body);
        throw CloudException(_messageFrom(json) ?? '云端请求失败');
      }
      return response;
    } catch (_) {
      client.close(force: true);
      rethrow;
    }
  }

  Map<String, dynamic> _decodeObject(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {
      // Normalize non-JSON responses.
    }
    return {'success': false, 'message': body.isEmpty ? '服务响应为空' : body};
  }

  String? _messageFrom(Map<String, dynamic> json) {
    return json['message'] as String? ?? json['msg'] as String?;
  }

  Future<Uint8List> _readResponseBytes(HttpClientResponse response) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  bool _looksLikeZip(Uint8List bytes) {
    if (bytes.length < 4) return false;
    return bytes[0] == 0x50 &&
        bytes[1] == 0x4b &&
        (bytes[2] == 0x03 || bytes[2] == 0x05 || bytes[2] == 0x07) &&
        (bytes[3] == 0x04 || bytes[3] == 0x06 || bytes[3] == 0x08);
  }

  String _messageFromDownloadBytes(Uint8List bytes) {
    final text = utf8.decode(bytes.take(2048).toList(), allowMalformed: true);
    final json = _decodeObject(text);
    return _messageFrom(json) ?? '下载失败：服务未返回 EPUB 文件';
  }

  String? _fileNameFromDisposition(String? value) {
    if (value == null || value.isEmpty) return null;
    final match =
        RegExp("filename\\*?=(?:UTF-8'')?\"?([^\";]+)\"?").firstMatch(value);
    return match == null ? null : Uri.decodeFull(match.group(1)!);
  }
}

class CloudException implements Exception {
  const CloudException(this.message);

  final String message;

  @override
  String toString() => message;
}

class AuthRequiredException extends CloudException {
  const AuthRequiredException(super.message);
}

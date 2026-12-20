part of '../../api.dart';

/// Size limits per media kind, shared by upload and forward download so the
/// two paths cannot drift apart.
int _mediaLimitMb(String kind) => switch (kind) {
  'image' => 20,
  'video' => 150,
  'audio' => 40,
  _ => 50,
};

/// Media transfer: presigned upload with the relay fallback, and permission-
/// checked download for forwarding. Mixed into [Api].
mixin _ApiMedia {
  Json? get session;
  Dio get dio;
  Uri uri(String path);
  Future<dynamic> request(String method, String path, [Json? body]);

  /// Download a forwarded attachment using the current user's permission,
  /// then re-upload it as the sender rather than copying another user's storageRef.
  Future<Uint8List> downloadForForward(Json attachment) async {
    final raw = attachment['url']?.toString() ?? '';
    final parsed = Uri.tryParse(raw);
    if (parsed == null || raw.isEmpty || parsed.userInfo.isNotEmpty) {
      throw const ApiError('Tệp không có đường dẫn tải hợp lệ.');
    }
    final target = parsed.hasScheme ? parsed : uri(raw);
    final localHttp =
        target.scheme == 'http' &&
        ['localhost', '127.0.0.1', '10.0.2.2'].contains(target.host);
    if (target.userInfo.isNotEmpty ||
        (target.scheme != 'https' && !localHttp)) {
      throw const ApiError('Địa chỉ tải tệp không an toàn.');
    }

    final limitMb = _mediaLimitMb(
      (attachment['contentType']?.toString() ?? '').split('/').first,
    );
    final limit = limitMb * 1024 * 1024;
    final origin = Uri.parse(Api.baseUrl);
    final sameOrigin =
        target.scheme == origin.scheme &&
        target.host == origin.host &&
        target.port == origin.port;
    // Signed external URLs must never receive the user's bearer token.
    final response = await dio.getUri<ResponseBody>(
      target,
      options: Options(
        responseType: ResponseType.stream,
        validateStatus: (_) => true,
        headers: {
          if (session != null && sameOrigin)
            'Authorization': 'Bearer ${session!['token']}',
        },
      ),
    );
    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw ApiError('Không thể tải tệp để chuyển tiếp ($status).', status);
    }
    final contentLength = int.tryParse(
      response.headers.value('content-length') ?? '',
    );
    if (contentLength != null && contentLength > limit) {
      throw ApiError('Tệp chuyển tiếp vượt quá $limitMb MB.');
    }
    final bytes = BytesBuilder(copy: false);
    final body = response.data;
    if (body == null) throw const ApiError('Tệp đính kèm trống.');
    await for (final part in body.stream.timeout(
      const Duration(seconds: 120),
    )) {
      if (bytes.length + part.length > limit) {
        throw ApiError('Tệp chuyển tiếp vượt quá $limitMb MB.');
      }
      bytes.add(part);
    }
    if (bytes.isEmpty) throw const ApiError('Tệp đính kèm trống.');
    return bytes.takeBytes();
  }

  Future<Json> upload(
    String scope,
    String name,
    String contentType,
    Uint8List bytes,
  ) async {
    final kind = contentType.split('/').first;
    final maxMb = _mediaLimitMb(kind);
    if (bytes.isEmpty || bytes.length > maxMb * 1024 * 1024) {
      throw ApiError('Tệp phải có dữ liệu và không quá $maxMb MB.');
    }
    if (scope != 'chat' && kind != 'image' && kind != 'video') {
      throw const ApiError('Chỉ chọn ảnh hoặc video.');
    }
    final data = object(
      await request('POST', '/api/media/presign', {
        'scope': scope,
        'name': name,
        'sizeBytes': bytes.length,
        'contentType': contentType,
      }),
    );
    final url = Uri.tryParse(data['uploadUrl']?.toString() ?? '');
    if (url == null || url.scheme != 'https' || url.userInfo.isNotEmpty) {
      throw const ApiError('Địa chỉ tải tệp không an toàn.');
    }
    Response<void> response;
    try {
      response = await dio.putUri<void>(
        url,
        data: bytes,
        options: Options(
          contentType: contentType,
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
          sendTimeout: const Duration(seconds: 120),
          receiveTimeout: const Duration(seconds: 120),
          // Presigned upload requests must not inherit the session token.
          headers: {'Content-Type': contentType},
        ),
      );
    } on DioException catch (error) {
      // Browsers block the direct S3 PUT when bucket CORS lacks this origin;
      // the backend relay streams the same bytes to S3 with a scoped token.
      final relayToken = data['relayToken']?.toString() ?? '';
      if (error.type != DioExceptionType.connectionError ||
          relayToken.isEmpty) {
        rethrow;
      }
      response = await dio.putUri<void>(
        Uri.parse(Api.baseUrl).replace(
          path: '/api/media/relay',
          queryParameters: {'ref': data['storageRef'].toString()},
        ),
        data: bytes,
        options: Options(
          contentType: contentType,
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
          sendTimeout: const Duration(seconds: 120),
          receiveTimeout: const Duration(seconds: 120),
          headers: {
            'Content-Type': contentType,
            'Authorization': 'Bearer ${session!['token']}',
            'X-ChatNet-Relay-Token': relayToken,
          },
        ),
      );
    }
    if ((response.statusCode ?? 0) < 200 || (response.statusCode ?? 0) >= 300) {
      throw const ApiError('Tải tệp thất bại. Chưa gửi nội dung.');
    }
    return {
      'storageRef': data['storageRef'],
      'name': name,
      'sizeBytes': bytes.length,
      'contentType': contentType,
      'kind': data['kind'],
      'url': data['downloadUrl'],
    };
  }
}

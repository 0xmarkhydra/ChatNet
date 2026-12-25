import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

final class _File extends PlatformFile {
  _File(this.name);
  @override
  final String name;
  @override
  Future<Uint8List> readAsBytes() async => Uint8List(1);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Picker extends FilePickerPlatform {
  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => [_File('one.png'), _File('two.png')];
}

/// The second upload waits for [second]; discard requests never finish.
class _ChatApi extends DemoApi {
  final second = Completer<void>();
  final discarded = <String>[];
  var uploads = 0;

  @override
  Future<Json> upload(
    String scope,
    String name,
    String contentType,
    Uint8List bytes,
  ) async {
    final number = ++uploads;
    if (number == 2) await second.future;
    return {
      ...await super.upload(scope, name, contentType, bytes),
      'storageRef': 'ref$number',
    };
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (path != '/api/media/discard') return super.request(method, path, body);
    discarded.addAll(List<String>.from(body!['storageRefs'] as List));
    return Completer<dynamic>().future;
  }
}

void main() {
  for (final scenario in ['failure', 'left room', 'other account', 'success']) {
    testWidgets('chat screen picks two files: $scenario', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final picker = FilePickerPlatform.instance;
      FilePickerPlatform.instance = _Picker();
      addTearDown(() => FilePickerPlatform.instance = picker);
      final api = _ChatApi()..stories.clear();
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      final room = find.byKey(const ValueKey('rail-room-2')).hitTestable();
      await tester.tap(room);
      await tester.pumpAndSettle();
      final media = find.byKey(const ValueKey('composer-quick-media'));
      await tester.tap(media);
      await tester.pump();
      await tester.pump();
      expect(api.uploads, 2);
      expect(tester.widget<IconButton>(media).onPressed, isNull);
      expect(api.discarded, isEmpty);

      switch (scenario) {
        case 'failure':
          api.second.completeError(const ApiError('original error'));
        case 'left room':
          await tester.tap(find.byTooltip('Quay lại').hitTestable());
          await tester.pump(const Duration(milliseconds: 400));
          api.second.complete();
        case 'other account':
          api.generation++;
          api.second.complete();
        default:
          api.second.complete();
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(api.discarded, switch (scenario) {
        'failure' => ['ref1'],
        'left room' => ['ref1', 'ref2'],
        _ => isEmpty,
      });
      if (scenario == 'failure') {
        expect(find.text('original error'), findsOneWidget);
      }
      if (scenario == 'failure' || scenario == 'other account') {
        // The hanging cleanup request does not keep the button disabled.
        expect(tester.widget<IconButton>(media).onPressed, isNotNull);
      }
      expect(
        find.byKey(const ValueKey('composer-pending-attachments')),
        scenario == 'success' ? findsOneWidget : findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    });
  }

  for (final cleanupStatus in [503, 0]) {
    test('failed third PUT, cleanup status $cleanupStatus', () async {
      final dio = Dio();
      final api = Api(dio: dio)..session = {'token': 'fixture'};
      final release = Completer<void>();
      final refs = <String>[];
      var puts = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (options.path.contains('/presign')) {
              handler.resolve(
                Response<String>(
                  requestOptions: options,
                  statusCode: 200,
                  data: jsonEncode({
                    'uploadUrl': 'https://fixture.invalid/file',
                    'storageRef': 'ref${puts + 1}',
                  }),
                ),
              );
            } else if (options.path.contains('/discard')) {
              expect(puts, greaterThanOrEqualTo(3));
              refs.addAll(
                List<String>.from(
                  jsonDecode(options.data as String)['storageRefs'],
                ),
              );
              unawaited(
                release.future.then((_) {
                  if (cleanupStatus == 0) {
                    handler.reject(
                      DioException(
                        requestOptions: options,
                        type: DioExceptionType.connectionError,
                      ),
                    );
                  } else {
                    handler.resolve(
                      Response<String>(
                        requestOptions: options,
                        statusCode: cleanupStatus,
                        data: '{}',
                      ),
                    );
                  }
                }),
              );
            } else {
              puts++;
              handler.resolve(
                Response<void>(
                  requestOptions: options,
                  statusCode: puts == 3 ? 500 : 200,
                ),
              );
            }
          },
        ),
      );
      final staged = <String>[];
      Future<Json> upload() =>
          api.upload('chat', 'file.png', 'image/png', Uint8List(1));
      for (var i = 0; i < 2; i++) {
        staged.add((await upload())['storageRef'] as String);
      }
      expect(refs, isEmpty);
      await expectLater(
        upload(),
        throwsA(
          isA<ApiError>().having(
            (e) => e.toString(),
            'original error',
            'Tải tệp thất bại. Chưa gửi nội dung.',
          ),
        ),
      );
      unawaited(api.discardChatMedia(staged, api.generation));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(refs, unorderedEquals(['ref1', 'ref2', 'ref3']));
      release.complete();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect((await upload())['storageRef'], 'ref4');
      dio.close();
    });
  }
  for (final scope in ['chat', 'feed']) {
    for (final changed in [false, true]) {
      test('$scope failure, changed account: $changed', () async {
        final dio = Dio();
        final api = Api(dio: dio)..session = {'token': 'fixture'};
        var discards = 0;
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              if (options.path.contains('/presign')) {
                handler.resolve(
                  Response<String>(
                    requestOptions: options,
                    statusCode: 200,
                    data: jsonEncode({
                      'uploadUrl': 'https://fixture.invalid/file',
                      'storageRef': 'ref1',
                    }),
                  ),
                );
              } else if (options.path.contains('/discard')) {
                discards++;
                handler.resolve(
                  Response<String>(
                    requestOptions: options,
                    statusCode: 204,
                    data: '',
                  ),
                );
              } else {
                if (changed) api.generation++;
                handler.resolve(
                  Response<void>(requestOptions: options, statusCode: 500),
                );
              }
            },
          ),
        );
        await expectLater(
          api.upload(scope, 'file.png', 'image/png', Uint8List(1)),
          throwsA(isA<ApiError>()),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(discards, scope == 'chat' && !changed ? 1 : 0);
        dio.close();
      });
    }
  }
}

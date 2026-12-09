import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:kazumi/services/player/playback_proxy.dart';
import 'package:kazumi/services/network/system_proxy_service.dart';
import 'package:kazumi/utils/dandan_credentials.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class LocalDanmakuException implements Exception {
  const LocalDanmakuException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Anonymous public sources run behind a private, read-only loopback service.
/// No upstream DanDanPlay credentials, browser cookies or accounts are reused.
class LocalDanmakuService {
  LocalDanmakuService._();
  static final instance = LocalDanmakuService._();
  static bool get enabled =>
      dandanCredentials.values.any((value) => value.isEmpty);

  Future<Uri>? _starting;
  Process? _process;
  String? _token;
  final Dio _dio =
      Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 4),
            receiveTimeout: const Duration(seconds: 45),
          ),
        )
        ..httpClientAdapter = IOHttpClientAdapter(
          createHttpClient: () => HttpClient()..findProxy = (_) => 'DIRECT',
        );

  Future<dynamic> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    CancelToken? cancelToken,
  }) async {
    final base = await (_starting ??= _start());
    try {
      final response = await _dio.getUri(
        base
            .resolve(path)
            .replace(
              queryParameters: queryParameters?.map(
                (key, value) => MapEntry(key, value.toString()),
              ),
            ),
        options: Options(headers: {'X-Kazumi-Local-Token': _token}),
        cancelToken: cancelToken,
      );
      final data = response.data;
      if (data is Map && data['success'] == false) {
        throw LocalDanmakuException(
          data['errorMessage']?.toString() ?? '公开弹幕来源暂时不可用',
        );
      }
      return data;
    } on DioException catch (error) {
      final data = error.response?.data;
      final message = data is Map ? data['errorMessage']?.toString() : null;
      throw LocalDanmakuException(message ?? '弹幕来源连接失败，请检查网络或稍后重试');
    }
  }

  Future<Uri> _start() async {
    try {
      final directory = p.join(
        p.dirname(Platform.resolvedExecutable),
        'danmaku-service',
      );
      final executable = File(p.join(directory, 'node.exe'));
      final script = File(p.join(directory, 'local-danmaku-bridge.mjs'));
      if (!await executable.exists() || !await script.exists()) {
        throw const LocalDanmakuException('弹幕组件不完整，请保留 danmaku-service 文件夹');
      }
      final support = await getApplicationSupportDirectory();
      final dataDirectory = Directory(
        p.join(support.path, 'danmaku-service-data'),
      );
      await dataDirectory.create(recursive: true);
      _token = base64UrlEncode(
        List<int>.generate(32, (_) => Random.secure().nextInt(256)),
      );
      final environment = <String, String>{
        for (final entry in Platform.environment.entries)
          if (const {
            'SYSTEMROOT',
            'WINDIR',
            'PATH',
            'TEMP',
            'TMP',
            'LOCALAPPDATA',
            'APPDATA',
            'USERPROFILE',
          }.contains(entry.key.toUpperCase()))
            entry.key: entry.value,
        'KAZUMI_DANMU_TOKEN': _token!,
        'KAZUMI_DANMU_SOURCES': 'bahamut,bilibili,tencent',
      };
      SystemProxyService.init();
      final proxy = currentPlaybackProxy();
      if (proxy != null) environment['KAZUMI_HTTP_PROXY'] = proxy;
      final process = await Process.start(
        executable.path,
        [script.path],
        workingDirectory: dataDirectory.path,
        environment: environment,
        includeParentEnvironment: false,
      );
      _process = process;
      final ready = Completer<Uri>();
      process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
            if (!line.startsWith('KAZUMI_DANMU_READY ') || ready.isCompleted)
              return;
            try {
              final data =
                  jsonDecode(line.substring('KAZUMI_DANMU_READY '.length))
                      as Map;
              ready.complete(
                Uri(
                  scheme: 'http',
                  host: '127.0.0.1',
                  port: data['port'] as int,
                ),
              );
            } catch (_) {
              ready.completeError(const LocalDanmakuException('弹幕组件启动响应无效'));
            }
          });
      // Consume diagnostics without logging private request tokens or titles.
      process.stderr.drain<void>();
      unawaited(
        process.exitCode.then((_) {
          if (identical(_process, process)) {
            _process = null;
            _starting = null;
          }
          if (!ready.isCompleted)
            ready.completeError(const LocalDanmakuException('弹幕组件未能启动'));
        }),
      );
      return await ready.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          process.kill();
          throw const LocalDanmakuException('弹幕组件启动超时');
        },
      );
    } catch (_) {
      _starting = null;
      rethrow;
    }
  }

  Future<void> dispose() async {
    final process = _process;
    _process = null;
    _starting = null;
    if (process == null) return;
    await process.stdin.close();
    await process.exitCode.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        process.kill();
        return -1;
      },
    );
  }
}

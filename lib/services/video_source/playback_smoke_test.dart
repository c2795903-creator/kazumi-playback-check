import 'dart:convert';
import 'dart:io';
import 'package:media_kit/media_kit.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:path_provider/path_provider.dart';
import 'playback_confirmation.dart';
import 'webview_video_source_service.dart';

/// Runs before runApp/window_manager, so no visible application is opened.
Future<void> runPlaybackSmokeTest(List<String> args) async {
  final fixture = File(args[args.indexOf('--probe-smoke-test') + 1]);
  final report = File(args[args.indexOf('--report') + 1]);
  final results = <String, Object?>{};
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    if (request.uri.path == '/video.mp4') {
      request.response.headers.contentType = ContentType('video', 'mp4');
      request.response.contentLength = await fixture.length();
      request.response.add(await fixture.readAsBytes());
    } else if (request.uri.path == '/watch') {
      request.response.headers.contentType = ContentType.html;
      request.response.write(
        '<html><video autoplay muted controls src="/video.mp4"></video></html>',
      );
    } else {
      request.response.headers.contentType = ContentType.html;
      request.response.write(
        '<html>This is a search page, not a video.</html>',
      );
    }
    await request.response.close();
  });
  try {
    for (final path in ['video.mp4', 'not-video.html']) {
      final player = Player();
      try {
        await player.setVolume(0);
        results[path] = await confirmPlaybackStarted(
          positions: player.stream.position,
          errors: player.stream.error,
          open: () =>
              player.open(Media('http://127.0.0.1:${server.port}/$path')),
          timeout: const Duration(seconds: 10),
        );
      } finally {
        await player.dispose();
      }
    }
    final support = await getApplicationSupportDirectory();
    results['isolated_storage'] = support.path.toLowerCase().contains(
      'kazumiplayabletest',
    );
    if (results['isolated_storage'] != true)
      throw StateError('Test storage was not isolated');
    final testing = await Directory.systemTemp.createTemp('kazumi-video-test-');
    await Hive.initFlutter(testing.path);
    await GStorage.init(dataDirectory: testing.path);
    final resolver = WebViewVideoSourceService();
    try {
      final source = await resolver
          .resolve(
            'http://127.0.0.1:${server.port}/watch',
            useLegacyParser: false,
            timeout: const Duration(seconds: 12),
          )
          .timeout(const Duration(seconds: 20));
      results['webview_resolved_video'] =
          Uri.parse(source.url).path == '/video.mp4';
      final player = Player(
        configuration: const PlayerConfiguration(vo: "null", muted: true),
      );
      try {
        await player.setVideoTrack(VideoTrack.auto());
        results['resolved_video_played'] = await confirmPlaybackStarted(
          positions: player.stream.position.where((_) {
            final video = player.state.videoParams;
            return (video.w ?? 0) > 0 && (video.h ?? 0) > 0;
          }),
          errors: player.stream.error,
          open: () => player.open(Media(source.url)),
        );
      } finally {
        await player.dispose();
      }
    } finally {
      await resolver.dispose().timeout(const Duration(seconds: 5));
      await Hive.close();
    }
    results['passed'] =
        results['video.mp4'] == true &&
        results['not-video.html'] == false &&
        results['webview_resolved_video'] == true &&
        results['resolved_video_played'] == true;
  } catch (error) {
    results['passed'] = false;
    results['error'] = error.toString();
  } finally {
    await server.close(force: true);
    await report.writeAsString(
      const JsonEncoder.withIndent('  ').convert(results),
    );
  }
  exit(results['passed'] == true ? 0 : 1);
}

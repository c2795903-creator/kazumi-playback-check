import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:canvas_danmaku/canvas_danmaku.dart' as canvas;
import 'package:kazumi/modules/danmaku/danmaku_module.dart';
import 'package:kazumi/pages/download/download_controller.dart';
import 'package:kazumi/pages/player/controller/player_danmaku_controller.dart';
import 'package:kazumi/services/storage/storage.dart';

class UnusedDownloads extends Fake implements DownloadController {}

void main() {
  late Directory temp;
  setUpAll(() async {
    temp = await Directory.systemTemp.createTemp('kazumi-canvas-v5-');
    Hive.init(temp.path);
    await GStorage.init(dataDirectory: temp.path);
  });
  tearDownAll(() => Hive.close());

  testWidgets('loaded public danmaku produces visible pixels on its playback second', (tester) async {
    final controller = PlayerDanmakuController(
      isLocalPlayback: () => false,
      downloadController: UnusedDownloads(),
    );
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Center(
      child: RepaintBoundary(key: boundaryKey, child: SizedBox(width: 360, height: 220,
        child: ColoredBox(color: Colors.black, child: canvas.DanmakuScreen(
          createdController: (value) => controller.canvasController = value,
          option: const canvas.DanmakuOption(),
        )),
      )),
    ))));
    await tester.pump();
    final boundary = boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    Future<Uint8List> pixels() async {
      final image = boundary.toImageSync();
      try {
        return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    }
    final before = await tester.runAsync(pixels);
    controller.beginDanmakuLoad();
    controller.applyDanmakuLoad(DanmakuLoadResult.success(
      danmakus: [DanmakuEntry.fromJson({'m':'Live danmaku sample','p':'1.0,5,16777215,[Gamer]'})],
      bangumiID: 1,
    ), enableDanmaku: true);
    expect(controller.danmakuOn, isTrue);
    for (final entry in controller.danmakusForPlaybackPosition(const Duration(seconds: 1))) {
      controller.canvasController.addDanmaku(canvas.DanmakuContentItem(
        entry.message, color: Colors.white, type: canvas.DanmakuItemType.top,
      ));
    }
    await tester.pump(const Duration(milliseconds: 250));
    final after = await tester.runAsync(pixels);
    expect(before, isNotNull);
    expect(after, isNotNull);
    expect(after, isNot(orderedEquals(before!)));
  });
}
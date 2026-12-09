import 'dart:convert';
import 'dart:io';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:kazumi/pages/download/download_controller.dart';
import 'package:kazumi/pages/player/controller/player_danmaku_controller.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/repositories/download_repository.dart';
import 'package:kazumi/request/apis/danmaku_api.dart';
import 'package:kazumi/services/download/download_manager.dart';
import 'package:kazumi/utils/media.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'local_danmaku_service.dart';

Future<void> runLocalDanmakuSmokeTest(List<String> args) async {
  final report = File(args[args.indexOf('--danmaku-smoke-test') + 1]);
  final results = <String, Object?>{};
  final temporary = await Directory.systemTemp.createTemp(
    'kazumi-danmaku-test-',
  );
  try {
    await Hive.initFlutter(temporary.path);
    await GStorage.init(dataDirectory: temporary.path);
    final search = await DanmakuApi.searchAnimes('葬送的芙莉莲');
    results['search_results'] = search.animes.length;
    final chosen = search.animes.firstWhere(
      (item) =>
          item.animeTitle.contains('(2023)') &&
          item.animeTitle.contains('bahamut'),
    );
    final details = await DanmakuApi.getDanDanEpisodesByDanDanBangumiID(
      chosen.animeId,
    );
    results['episodes'] = details.episodes.length;
    final comments = await DanmakuApi.getDanDanmakuByEpisodeID(
      details.episodes.first.episodeId,
    );
    results['manual_comments'] = comments.length;
    results['gamer_source_tag'] = comments.any(
      (comment) => comment.source.contains('Gamer'),
    );
    final autoId = await DanmakuApi.getDanDanBangumiIDByBgmBangumiID(400602);
    final automatic = await DanmakuApi.getDanDanmaku(autoId, 1);
    results['automatic_comments'] = automatic.length;
    final (_, affectedComments) = await DanmakuApi.getPublicEpisodeDanmaku(
      554779,
      1,
      title: '学生会也有洞！',
      originalTitle: '生徒会にも穴はある！',
    );
    results['affected_episode_comments'] = affectedComments.length;
    final enableDanmaku = GStorage.getSetting<bool>(
      SettingsKeys.danmakuEnabledByDefault,
    );
    final player = PlayerDanmakuController(
      isLocalPlayback: () => false,
      downloadController: DownloadController(
        DownloadRepository(),
        DownloadManager(),
        PluginsController(),
      ),
    );
    final laterEpisodes = [
      (400602, '葬送的芙莉莲', '葬送のフリーレン', 2023, '第28话', 28),
      (554779, '学生会也有洞！', '生徒会にも穴はある！', null, '第2话', 2),
      (554779, '学生会也有洞！', '生徒会にも穴はある！', null, '第5话', 5),
      (507819, '一人之下 第六季', '一人之下 第6季', 2026, '第6季 第3话', 3),
    ];
    final laterResults = <Map<String, Object>>[];
    results['later_episodes'] = laterResults;
    for (final (id, title, originalTitle, year, label, episode)
        in laterEpisodes) {
      player.beginDanmakuLoad();
      final cleared = player.danDanmakus.isEmpty;
      final number = extractEpisodeNumber(label);
      final loaded = await player.fetchDanmaku(
        id,
        'verification',
        number,
        title: title,
        originalTitle: originalTitle,
        episodeTitle: label,
        airYear: year,
      );
      player.applyDanmakuLoad(loaded, enableDanmaku: enableDanmaku);
      laterResults.add({
        'title': title,
        'episode': episode,
        'comments': loaded.danmakus.length,
        'sources': loaded.danmakus.map((row) => row.source).toSet().toList(),
        'previous_comments_cleared': cleared,
        'ready_to_display':
            number == episode &&
            loaded.hasDanmakus &&
            player.danmakuOn &&
            !player.danmakuLoading &&
            player.danDanmakus.isNotEmpty,
      });
    }
    final (_, missing) = await DanmakuApi.getPublicEpisodeDanmaku(
      400602,
      9999,
      title: '葬送的芙莉莲',
      originalTitle: '葬送のフリーレン',
      airYear: 2023,
    );
    results['missing_episode_comments'] = missing.length;
    results['danmaku_enabled_by_default'] = enableDanmaku;
    results['correct_season'] = autoId == chosen.animeId;
    results['passed'] =
        affectedComments.isNotEmpty &&
        laterResults.every(
          (row) =>
              row['previous_comments_cleared'] == true &&
              row['ready_to_display'] == true,
        ) &&
        (laterResults.last['sources'] as List<String>).contains('[qq]') &&
        missing.isEmpty &&
        results['danmaku_enabled_by_default'] == true &&
        comments.isNotEmpty &&
        automatic.isNotEmpty &&
        results['correct_season'] == true &&
        results['gamer_source_tag'] == true;
  } catch (error) {
    results['passed'] = false;
    results['error'] = error.toString();
  } finally {
    await LocalDanmakuService.instance.dispose();
    await Hive.close();
    await report.writeAsString(
      const JsonEncoder.withIndent('  ').convert(results),
    );
  }
  exit(results['passed'] == true ? 0 : 1);
}

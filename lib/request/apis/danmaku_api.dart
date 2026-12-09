import 'package:kazumi/modules/danmaku/danmaku_ch_convert.dart';
import 'package:kazumi/modules/danmaku/danmaku_episode_response.dart';
import 'package:kazumi/modules/danmaku/danmaku_module.dart';
import 'package:kazumi/modules/danmaku/danmaku_search_response.dart';
import 'package:kazumi/request/clients/danmaku_client.dart';
import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/danmaku/local_danmaku_service.dart';
import 'package:kazumi/utils/local_danmaku_episode.dart';
import 'package:kazumi/services/storage/storage.dart';

class DanmakuApi {
  static final DanmakuClient _client = DanmakuClient.instance;

  static Future<int> getDanDanBangumiIDByBgmBangumiID(
    int bgmBangumiID, {
    String? title,
  }) async {
    final path = ApiEndpoints.formatUrl(
      ApiEndpoints.dandanAPIInfoByBgmBangumiId,
      [bgmBangumiID],
    );
    final endPoint = ApiEndpoints.dandanAPIDomain + path;
    final jsonData = await _client.get(
      endPoint,
      queryParameters:
          LocalDanmakuService.enabled &&
              title != null &&
              title.trim().isNotEmpty
          ? {'title': title}
          : null,
    );
    return DanmakuEpisodeResponse.fromJson(jsonData).bangumiId;
  }

  static Future<DanmakuEpisodeResponse> getDanDanEpisodesByDanDanBangumiID(
    int bangumiID,
  ) async {
    final path = ApiEndpoints.dandanAPIInfo + bangumiID.toString();
    final endPoint = ApiEndpoints.dandanAPIDomain + path;
    final jsonData = await _client.get(endPoint);
    return DanmakuEpisodeResponse.fromJson(jsonData);
  }

  // v2 episode search avoids the anime search's 25-result cap.
  // Fetch full episode lists separately; search results can truncate them.
  static Future<DanmakuSearchResponse> searchAnimes(String title) async {
    final endPoint =
        ApiEndpoints.dandanAPIDomain + ApiEndpoints.dandanAPISearchEpisodes;
    final jsonData = await _client.get(
      endPoint,
      queryParameters: {'anime': title, 'v2': 'true'},
    );
    return DanmakuSearchResponse.fromJson(jsonData);
  }

  static Future<List<DanmakuEntry>> getDanDanmaku(
    int bangumiID,
    int episode,
  ) async {
    if (bangumiID == 0) {
      return [];
    }
    if (LocalDanmakuService.enabled) {
      final details = await getDanDanEpisodesByDanDanBangumiID(bangumiID);
      final episodeId = selectLocalDanmakuEpisode(details.episodes, episode);
      return episodeId == null ? [] : _getComments(episodeId.toString());
    }
    // Automatic matching relies on an undocumented episode ID convention.
    return _getComments('$bangumiID${episode.toString().padLeft(4, '0')}');
  }

  static Future<(int, List<DanmakuEntry>)> getPublicEpisodeDanmaku(
    int bangumiId,
    int episode, {
    String? title,
    String? originalTitle,
    String? episodeTitle,
    int? airYear,
  }) async {
    final path = ApiEndpoints.formatUrl(
      ApiEndpoints.dandanAPIInfoByBgmBangumiId,
      [bangumiId],
    );
    final data = await _client.get(
      ApiEndpoints.dandanAPIDomain + path,
      queryParameters: {
        'episode': episode.toString(),
        if (title != null && title.isNotEmpty) 'title': title,
        if (originalTitle != null && originalTitle != title)
          'originalTitle': originalTitle,
        if (episodeTitle != null && episodeTitle.isNotEmpty)
          'episodeTitle': episodeTitle,
        if (airYear != null && airYear >= 1900 && airYear <= 2100)
          'airYear': airYear.toString(),
      },
    );
    return (
      (data['animeId'] as num?)?.toInt() ?? 0,
      _parseComments(data['comments']),
    );
  }

  static List<DanmakuEntry> _parseComments(Object? comments) {
    if (comments is! List) return [];
    final parsed = <DanmakuEntry>[];
    for (final row in comments.whereType<Map<String, dynamic>>()) {
      try {
        final entry = DanmakuEntry.fromJson(row);
        if (entry.time.isFinite &&
            entry.time >= 0 &&
            entry.message.isNotEmpty) {
          parsed.add(entry);
        }
      } catch (_) {
        // A malformed entry should not hide all otherwise usable comments.
      }
    }
    return parsed;
  }

  static Future<List<DanmakuEntry>> getDanDanmakuByEpisodeID(int episodeID) =>
      _getComments(episodeID.toString());

  static Future<List<DanmakuEntry>> _getComments(String episodeID) async {
    final endPoint =
        '${ApiEndpoints.dandanAPIDomain}${ApiEndpoints.dandanAPIComment}$episodeID';
    final conversion = DanmakuChConvert.fromValue(
      GStorage.getSetting(SettingsKeys.danmakuChConvert),
    );
    KazumiLogger().i('Danmaku: final request URL $endPoint');
    final jsonData = await _client.get(
      endPoint,
      queryParameters: {
        'withRelated': 'true',
        'chConvert': conversion.value.toString(),
      },
    );
    return _parseComments(jsonData['comments']);
  }
}

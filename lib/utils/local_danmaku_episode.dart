import 'package:kazumi/modules/danmaku/danmaku_episode_response.dart';

/// Public backends have independent episode IDs; never synthesize DanDan IDs.
int? selectLocalDanmakuEpisode(List<DanmakuEpisode> episodes, int requested) {
  if (requested < 1) return null;
  final titleNumber = RegExp(r'第\s*(\d+)\s*[集话話回]');
  for (final episode in episodes) {
    final match = titleNumber.firstMatch(episode.episodeTitle);
    if (match != null && int.tryParse(match.group(1)!) == requested) return episode.episodeId;
  }
  for (final episode in episodes) {
    if (episode.episodeNumber == requested) return episode.episodeId;
  }
  return requested <= episodes.length ? episodes[requested - 1].episodeId : null;
}

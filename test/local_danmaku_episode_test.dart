import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/modules/danmaku/danmaku_episode_response.dart';
import 'package:kazumi/utils/local_danmaku_episode.dart';

void main() {
  final episodes = [
    DanmakuEpisode(episodeId: 10030, episodeTitle: '【bahamut】 第29集', episodeNumber: 1),
    DanmakuEpisode(episodeId: 10031, episodeTitle: '【bahamut】 第30集', episodeNumber: 2),
  ];
  test('uses real backend IDs for season-relative numbering', () {
    expect(selectLocalDanmakuEpisode(episodes, 1), 10030);
    expect(selectLocalDanmakuEpisode(episodes, 2), 10031);
  });
  test('also supports absolute episode numbering for later seasons', () {
    expect(selectLocalDanmakuEpisode(episodes, 29), 10030);
    expect(selectLocalDanmakuEpisode(episodes, 30), 10031);
  });
  test('never fabricates an episode ID outside the available list', () {
    expect(selectLocalDanmakuEpisode(episodes, 0), isNull);
    expect(selectLocalDanmakuEpisode(episodes, 99), isNull);
  });
  test('public JSON IDs and episode numbers survive a cache round trip', () {
    final episode = DanmakuEpisode.fromJson({
      'episodeId': '10030', 'episodeTitle': '第29集', 'episodeNumber': '1',
    });
    final restored = DanmakuEpisode.fromJson(episode.toJson());
    expect(restored.episodeId, 10030);
    expect(restored.episodeNumber, 1);
  });
}

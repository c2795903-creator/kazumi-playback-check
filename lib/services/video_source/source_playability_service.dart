import 'dart:async';
import 'dart:convert';

import 'package:kazumi/services/video_source/video_source_format.dart';
import 'package:kazumi/services/video_source/video_source_service.dart';
import 'package:kazumi/services/player/playback_proxy.dart';
import 'package:kazumi/modules/roads/road_module.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart';
import 'package:kazumi/services/video_source/playback_confirmation.dart';
import 'package:kazumi/services/video_source/webview_video_source_service.dart';
import 'package:media_kit/media_kit.dart';

class SourcePlayabilityResult {
  const SourcePlayabilityResult(
    this.playable,
    this.label, {
    this.roads,
    this.verifiedEpisode,
  });
  final bool playable;
  final String label;
  final List<Road>? roads;
  final VerifiedEpisodeSource? verifiedEpisode;
}

class _CachedProbe {
  _CachedProbe(this.result) : created = DateTime.now();
  final SourcePlayabilityResult result;
  final DateTime created;
  bool get fresh {
    if (result.playable) {
      final verified = result.verifiedEpisode;
      return verified != null &&
          verified.isFresh &&
          verified.proxy == currentPlaybackProxy();
    }
    return DateTime.now().difference(created) < const Duration(minutes: 1);
  }
}

class _ProbeJob {
  _ProbeJob(this.key, this.plugin, this.item);
  final String key;
  final Plugin plugin;
  final SearchItem item;
  final result = Completer<SourcePlayabilityResult>();
  final cancelled = Completer<void>();
  final ruleCancel = RuleCancelToken();
  final resolver = WebViewVideoSourceService();
  void cancel() {
    ruleCancel.cancel();
    resolver.cancel();
    if (!cancelled.isCompleted) cancelled.complete();
  }
}

/// Two muted playback trials at most. Never launches the visible player route.
class SourcePlayabilityService {
  static final _cache = <String, _CachedProbe>{};
  final _queued = <_ProbeJob>[];
  final _running = <_ProbeJob>{};
  bool _disposed = false;

  static String keyFor(Plugin plugin, SearchItem item) =>
      '${jsonEncode(plugin.toJson())}\u0000${item.src}';

  Future<SourcePlayabilityResult> check(Plugin plugin, SearchItem item) {
    if (_disposed)
      return Future.value(const SourcePlayabilityResult(false, '已取消'));
    final key = keyFor(plugin, item);
    final cached = _cache[key];
    if (cached != null && cached.fresh) return Future.value(cached.result);
    final job = _ProbeJob(key, plugin, item);
    _queued.add(job);
    _pump();
    return job.result.future;
  }

  void _pump() {
    while (!_disposed && _running.length < 2 && _queued.isNotEmpty) {
      final job = _queued.removeAt(0);
      _running.add(job);
      unawaited(_execute(job));
    }
  }

  Future<void> _execute(_ProbeJob job) async {
    SourcePlayabilityResult result;
    try {
      result = await _probe(job);
    } catch (_) {
      result = const SourcePlayabilityResult(false, '检测未通过');
    } finally {
      await job.resolver
          .dispose()
          .timeout(const Duration(seconds: 5))
          .catchError((Object _) {});
    }
    if (_disposed || job.cancelled.isCompleted) {
      result = const SourcePlayabilityResult(false, '已取消');
    } else {
      if (_cache.length >= 300) _cache.remove(_cache.keys.first);
      _cache[job.key] = _CachedProbe(result);
    }
    if (!job.result.isCompleted) job.result.complete(result);
    _running.remove(job);
    _pump();
  }

  Future<SourcePlayabilityResult> _probe(_ProbeJob job) async {
    final roads = await job.plugin
        .queryChapterRoads(job.item.src, cancelToken: job.ruleCancel)
        .timeout(
          const Duration(seconds: 20),
          onTimeout: () {
            job.ruleCancel.cancel();
            throw TimeoutException('playlist');
          },
        );
    if (roads.isEmpty) return const SourcePlayabilityResult(false, '无播放列表');
    if (!job.plugin.useNativePlayer) {
      return const SourcePlayabilityResult(false, '网页播放源，请在全部来源中查看');
    }
    // A failure on one line is not proof that all lines fail.
    final candidates = roads.asMap().entries.where(
      (item) => item.value.data.isNotEmpty,
    );
    for (final candidate in candidates.take(2)) {
      final road = candidate.value;
      if (job.cancelled.isCompleted) break;
      Player? player;
      try {
        final episodeUrl = job.plugin.buildFullUrl(road.data.first);
        final source = await job.resolver
            .resolve(
              episodeUrl,
              useLegacyParser: job.plugin.useLegacyParser,
              timeout: const Duration(seconds: 20),
            )
            .timeout(
              const Duration(seconds: 25),
              onTimeout: () {
                job.resolver.cancel();
                throw TimeoutException('video resolver');
              },
            );
        if (job.cancelled.isCompleted) break;
        player = Player(
          configuration: const PlayerConfiguration(vo: "null", muted: true),
        );
        await player
            .setVideoTrack(VideoTrack.auto())
            .timeout(const Duration(seconds: 5));
        final trialPlayer = player;
        final proxy = currentPlaybackProxy();
        final native = trialPlayer.platform;
        if (native is NativePlayer) {
          if (proxy != null) await native.setProperty('http-proxy', proxy);
          if (source.format == VideoSourceFormat.hls) {
            await native.setProperty('demuxer-lavf-format', 'hls');
          }
        }
        final headers = job.plugin.buildHttpHeaders();
        final playable = await confirmPlaybackStarted(
          positions: trialPlayer.stream.position.where((_) {
            final video = trialPlayer.state.videoParams;
            return (video.w ?? 0) > 0 && (video.h ?? 0) > 0;
          }),
          errors: trialPlayer.stream.error,
          cancelled: job.cancelled.future,
          open: () => trialPlayer.open(Media(source.url, httpHeaders: headers)),
        );
        if (playable && !job.cancelled.isCompleted) {
          return SourcePlayabilityResult(
            true,
            '首集播放检测通过',
            roads: List.unmodifiable(roads),
            verifiedEpisode: VerifiedEpisodeSource(
              roadIndex: candidate.key,
              episodeUrl: episodeUrl,
              source: source,
              httpHeaders: headers,
              proxy: proxy,
            ),
          );
        }
      } catch (_) {
        // Try the next line without exposing signed media URLs in the UI.
      } finally {
        await player
            ?.dispose()
            .timeout(const Duration(seconds: 5))
            .catchError((Object _) {});
      }
    }
    return const SourcePlayabilityResult(false, '首集检测未通过，可重新检测');
  }

  void invalidate() => _cache.clear();

  void dispose() {
    _disposed = true;
    for (final job in [..._queued, ..._running]) {
      job.cancel();
      if (!job.result.isCompleted) {
        job.result.complete(const SourcePlayabilityResult(false, '已取消'));
      }
    }
    _queued.clear();
  }
}

import 'dart:async';

/// Subscribe before opening: a fast local source may emit during open().
/// A resolved URL or a nonzero duration alone does not prove playback works.
Future<bool> confirmPlaybackStarted({
  required Stream<Duration> positions,
  required Stream<String> errors,
  required Future<void> Function() open,
  Future<void>? cancelled,
  Duration timeout = const Duration(seconds: 12),
}) async {
  final result = Completer<bool>();
  void finish(bool value) {
    if (!result.isCompleted) result.complete(value);
  }

  final positionSub = positions.listen((position) {
    if (position >= const Duration(milliseconds: 300)) finish(true);
  }, onError: (Object _) => finish(false));
  final errorSub = errors.listen(
    (_) => finish(false),
    onError: (Object _) => finish(false),
  );
  final timer = Timer(timeout, () => finish(false));
  if (cancelled != null) unawaited(cancelled.then((_) => finish(false)));
  unawaited(Future<void>.sync(open).catchError((Object _) => finish(false)));
  try {
    return await result.future;
  } finally {
    timer.cancel();
    await positionSub.cancel();
    await errorSub.cancel();
  }
}

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kazumi/services/video_source/playback_confirmation.dart';

void main() {
  late StreamController<Duration> positions;
  late StreamController<String> errors;
  setUp(() {
    positions = StreamController<Duration>.broadcast(sync: true);
    errors = StreamController<String>.broadcast(sync: true);
  });
  tearDown(() async {
    await positions.close();
    await errors.close();
  });

  test('receives playback that starts synchronously during open', () async {
    expect(
      await confirmPlaybackStarted(
        positions: positions.stream,
        errors: errors.stream,
        open: () async => positions.add(const Duration(milliseconds: 500)),
      ),
      isTrue,
    );
  });
  test('a media URL and zero progress are not a playback success', () async {
    expect(
      await confirmPlaybackStarted(
        positions: positions.stream,
        errors: errors.stream,
        open: () async => positions.add(Duration.zero),
        timeout: const Duration(milliseconds: 10),
      ),
      isFalse,
    );
  });
  test('decoder or network error rejects the source', () async {
    expect(
      await confirmPlaybackStarted(
        positions: positions.stream,
        errors: errors.stream,
        open: () async => errors.add('HTTP 403'),
      ),
      isFalse,
    );
  });
  test('open failure is handled without an unhandled future', () async {
    expect(
      await confirmPlaybackStarted(
        positions: positions.stream,
        errors: errors.stream,
        open: () async => throw StateError('invalid media'),
      ),
      isFalse,
    );
  });
  test('closing the source panel cancels a stalled trial', () async {
    final cancellation = Completer<void>();
    final trial = confirmPlaybackStarted(
      positions: positions.stream,
      errors: errors.stream,
      open: () async {},
      cancelled: cancellation.future,
    );
    cancellation.complete();
    expect(await trial, isFalse);
    expect(positions.hasListener, isFalse);
    expect(errors.hasListener, isFalse);
  });
}

import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

String decodeVideoSource(String iframeUrl) {
  final decodedUrl = Uri.decodeFull(iframeUrl);
  final regExp = RegExp(
    r'(http[s]?://.*?\.m3u8)|(http[s]?://.*?\.mp4)',
    caseSensitive: false,
  );

  final uri = Uri.parse(decodedUrl);
  final params = uri.queryParameters;

  var matchedUrl = iframeUrl;
  params.forEach((key, value) {
    if (regExp.hasMatch(value)) {
      matchedUrl = value;
      return;
    }
  });

  return Uri.encodeFull(matchedUrl);
}

int extractEpisodeNumber(String input) {
  final title = input.trim().replaceAllMapped(
    RegExp(r'[０-９]'),
    (match) => String.fromCharCode(match[0]!.codeUnitAt(0) - 0xFEE0),
  );
  final match =
      RegExp(r'(?:^|[^\d.．])(?:第\s*)?(\d+)\s*[集话話回]').firstMatch(title) ??
      RegExp(
        r'(?:^|[^a-z0-9])(?:s\d+\s*)?ep?\s*(\d+)(?=$|[^0-9.．])',
        caseSensitive: false,
      ).firstMatch(title) ??
      RegExp(r'^[第]?\s*(\d+)$').firstMatch(title);
  return int.tryParse(match?.group(1) ?? '') ?? 0;
}

Future<String> getPlayerTempPath() async {
  final directory = await getTemporaryDirectory();
  return directory.path;
}

String buildShadersAbsolutePath(String baseDirectory, List<String> shaders) {
  final absolutePaths = shaders.map((shader) {
    return path.join(baseDirectory, shader);
  }).toList();
  if (Platform.isWindows) {
    return absolutePaths.join(';');
  }
  return absolutePaths.join(':');
}

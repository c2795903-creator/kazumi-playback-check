import 'dart:convert';
import 'dart:io';

import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:kazumi/request/apis/bangumi_api.dart';
import 'package:kazumi/services/network/bangumi_acceleration.dart';
import 'package:kazumi/services/network/system_proxy_service.dart';
import 'package:kazumi/services/storage/storage.dart';

Future<void> runSearchSmokeTest(String reportPath) async {
  final temporary = await Directory.systemTemp.createTemp(
    'kazumi-search-test-',
  );
  final results = <String, Object?>{};
  try {
    await Hive.initFlutter(temporary.path);
    await GStorage.init(dataDirectory: temporary.path);
    await GStorage.putSetting(SettingsKeys.bangumiAcceleration, 'mirror');
    SystemProxyService.init();

    final searchMode = BangumiAcceleration.forApiRequest(
      Uri.https('api.bgm.tv', '/v0/search/subjects'),
      'POST',
    );
    final calendarMode = BangumiAcceleration.forApiRequest(
      Uri.https('api.bgm.tv', '/calendar'),
      'GET',
    );
    final page = await BangumiApi.bangumiSearch('葬送的芙莉莲');
    final matchingTitle = page?.items.any((item) => item.id == 400602) ?? false;

    results.addAll({
      'search_mode': searchMode.name,
      'public_mirror_mode': calendarMode.name,
      'result_count': page?.items.length ?? 0,
      'matching_title': matchingTitle,
      'passed':
          searchMode == BangumiAcceleration.direct &&
          calendarMode == BangumiAcceleration.mirror &&
          matchingTitle,
    });
  } catch (error) {
    results['passed'] = false;
    results['error'] = error.toString();
  } finally {
    await Hive.close();
    await File(
      reportPath,
    ).writeAsString(const JsonEncoder.withIndent('  ').convert(results));
  }
  exit(results['passed'] == true ? 0 : 1);
}

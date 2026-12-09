import 'package:kazumi/request/config/api_endpoints.dart';
import 'package:kazumi/services/network/acceleration_mode.dart';
import 'package:kazumi/utils/bangumi_mirror_credentials.dart';
import 'package:kazumi/services/storage/storage.dart';

enum BangumiAcceleration implements AccelerationMode {
  direct,
  ech,
  mirror;

  static BangumiAcceleration get current =>
      values.asNameMap()[GStorage.getSetting(
        SettingsKeys.bangumiAcceleration,
      )] ??
      (GStorage.getSetting(SettingsKeys.enableBangumiProxy) ? mirror : direct);

  static BangumiAcceleration forApiRequest(Uri uri, String method) {
    final mode = current;
    if (mode == mirror &&
        requiresMirrorSignature(uri, method) &&
        bangumiMirrorCredentials.values.any((value) => value.isEmpty)) {
      return direct;
    }
    return mode;
  }

  static bool requiresMirrorSignature(Uri uri, String method) {
    if (!ApiEndpoints.bangumiPublicApiHosts.contains(uri.host)) return false;
    final path = uri.path;
    if (method == 'POST') return path == '/v0/search/subjects';
    if (method != 'GET' || !path.endsWith('/comments')) return false;

    return path.startsWith('/p1/subjects/') ||
        path.startsWith('/p1/episodes/') ||
        path.startsWith('/p1/characters/');
  }

  @override
  String get label => switch (this) {
    direct => '直连',
    ech => 'ECH',
    mirror => '镜像',
  };

  @override
  String get description => switch (this) {
    direct => '访问官方接口',
    ech => '启用加密握手',
    mirror => '镜像接口（默认）',
  };
}

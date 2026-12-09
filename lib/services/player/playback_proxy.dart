import 'package:kazumi/services/network/proxy_utils.dart';
import 'package:kazumi/services/network/system_proxy_service.dart';
import 'package:kazumi/services/storage/storage.dart';

String? currentPlaybackProxy() {
  final system = SystemProxyService.proxyFor('https');
  if (system != null) {
    return Uri(scheme: 'http', host: system.$1, port: system.$2).toString();
  }
  if (!GStorage.getSetting(SettingsKeys.proxyEnable)) return null;
  return ProxyUtils.getFormattedProxyUrl(
    GStorage.getSetting(SettingsKeys.proxyUrl),
  );
}

import 'dart:async';

import 'package:kazumi/services/player/playback_proxy.dart';
import 'package:kazumi/services/video_source/source_playability_service.dart';

import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:flutter_modular/flutter_modular.dart';
import 'package:kazumi/bean/dialog/dialog_helper.dart';
import 'package:kazumi/bean/dialog/material_bottom_sheet.dart';
import 'package:kazumi/bean/widget/kazumi_menu.dart';
import 'package:kazumi/bean/widget/loading_indicator.dart';
import 'package:kazumi/bean/widget/empty_state_widget.dart';
import 'package:kazumi/bean/widget/split_list_row.dart';
import 'package:kazumi/bean/widget/state_presentation.dart';
import 'package:kazumi/modules/search/plugin_search_module.dart';
import 'package:kazumi/pages/collect/collect_controller.dart';
import 'package:kazumi/pages/info/info_controller.dart';
import 'package:kazumi/pages/video/video_playback_args.dart';
import 'package:kazumi/plugins/anti_crawler_config.dart';
import 'package:kazumi/plugins/plugins.dart';
import 'package:kazumi/plugins/plugins_controller.dart';
import 'package:kazumi/services/logging/logger.dart';
import 'package:kazumi/services/plugin/captcha_verification_service.dart';
import 'package:kazumi/services/plugin/plugin_search_service.dart';
import 'package:kazumi/services/plugin/rule_engine_models.dart'
    show RuleCancelToken;
import 'package:kazumi/utils/device.dart';
import 'package:url_launcher/url_launcher.dart';

part 'source_alias_dialog.dart';
part 'source_captcha_flow.dart';
part 'source_sheet_view.dart';

class SourceSheet extends StatefulWidget {
  const SourceSheet({super.key, required this.infoController});

  final InfoController infoController;

  @override
  State<SourceSheet> createState() => _SourceSheetState();
}

class _SourceSheetState extends State<SourceSheet> with KazumiDialogOwner {
  final CollectController _collectController = inject<CollectController>();
  final PluginsController _pluginsController = inject<PluginsController>();
  final Map<String, String> _sourceKeywords = {};

  SourcePlayabilityService _playability = SourcePlayabilityService();
  final Map<String, SourcePlayabilityResult?> _probeResults = {};
  bool _onlyPlayable = true;
  int _probeGeneration = 0;

  String _resultKey(String name, SearchItem result) =>
      '$name\u0000${result.src}';

  void _queueProbes(List<_SourceSearchGroup> groups) {
    if (!mounted) return;
    var added = false;
    final generation = _probeGeneration;
    for (final group in groups.where((group) => group.hasResults)) {
      final plugin = _pluginFor(group.name);
      for (final result in group.results) {
        final key = _resultKey(group.name, result);
        if (_probeResults.containsKey(key)) continue;
        _probeResults[key] = null;
        added = true;
        unawaited(
          _playability.check(plugin, result).then((value) {
            if (!mounted || generation != _probeGeneration) return;
            setState(() => _probeResults[key] = value);
          }),
        );
      }
    }
    if (added) setState(() {});
  }

  void _resetProbes() {
    _probeGeneration++;
    _playability.dispose();
    _playability = SourcePlayabilityService()..invalidate();
    setState(() => _probeResults.clear());
  }

  late final String _keyword;
  late final PluginSearchService _searchService;
  late final _SourceCaptchaFlow _captchaFlow;

  @override
  void initState() {
    super.initState();
    final item = widget.infoController.bangumiItem;
    _keyword = item.nameCn.isEmpty ? item.name : item.nameCn;
    _searchService = PluginSearchService(
      infoController: widget.infoController,
      pluginsController: _pluginsController,
    );
    _captchaFlow = _SourceCaptchaFlow(
      onVerified: _showVerifiedResult,
      onCancelled: (plugin) => _retry(plugin.name),
    );
    _searchService.queryAllSource(_keyword);
  }

  @override
  void dispose() {
    _probeGeneration++;
    _playability.dispose();
    _searchService.cancel();
    _captchaFlow.dispose();
    super.dispose();
  }

  String _keywordFor(String name) => _sourceKeywords[name] ?? _keyword;

  Plugin _pluginFor(String name) =>
      _pluginsController.pluginList.firstWhere((plugin) => plugin.name == name);

  void _querySource(String keyword, String pluginName) {
    final trimmed = keyword.trim();
    if (!mounted || trimmed.isEmpty) return;
    _resetProbes();
    setState(() => _sourceKeywords[pluginName] = trimmed);
    _searchService.querySource(trimmed, pluginName);
  }

  void _retry(String name) => _querySource(_keywordFor(name), name);

  void _showVerifiedResult(Plugin plugin, String pageHtml) {
    if (!mounted) return;
    if (_searchService.applyHarvestedSearchResult(plugin.name, pageHtml)) {
      KazumiDialog.showToast(message: '验证成功');
      return;
    }
    _captchaFlow.showSuccess(
      plugin.name,
      onComplete: () => _retry(plugin.name),
    );
  }

  Future<void> _openInBrowser(String name) async {
    final plugin = _pluginFor(name);
    final targetUrl = plugin.usesApiSearch
        ? plugin.baseUrl
        : plugin.searchURL.replaceAll(
            '@keyword',
            Uri.encodeQueryComponent(_keywordFor(name)),
          );
    try {
      if (await launchUrl(
        Uri.parse(targetUrl),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (error) {
      KazumiLogger().w('SourceSheet: failed to open browser', error: error);
    }
    if (mounted) KazumiDialog.showToast(message: '无法打开浏览器，请稍后重试');
  }

  Future<void> _openSearchItem(String name, SearchItem searchItem) async {
    if (dialogs.isRunning) return;
    final plugin = _pluginFor(name);
    await dialogs.run(
      (task) async {
        final key = _resultKey(name, searchItem);
        var checked = _probeResults[key];
        final previous = checked?.verifiedEpisode;
        if (_onlyPlayable &&
            (previous?.isFresh != true ||
                previous?.proxy != currentPlaybackProxy())) {
          checked = await task.loading(
            message: '正在重新检测播放来源',
            barrierDismissible: isDesktop(),
            action: () => _playability.check(plugin, searchItem),
          );
          if (!mounted || checked == null) return;
          setState(() => _probeResults[key] = checked);
          if (!checked.playable) {
            KazumiDialog.showToast(message: '该来源重新检测未通过，请选择其他来源');
            return;
          }
        }
        final verified = _onlyPlayable ? checked?.verifiedEpisode : null;
        final cancelToken = RuleCancelToken();
        final roads =
            (verified != null ? checked?.roads : null) ??
            await task.loading(
              message: '正在获取播放列表',
              barrierDismissible: isDesktop(),
              onCancel: cancelToken.cancel,
              action: () => plugin.queryChapterRoads(
                searchItem.src,
                cancelToken: cancelToken,
              ),
            );
        if (roads == null) return;
        if (roads.isEmpty) throw ChapterErrorException(plugin.name);
        task.withContext(
          (context) => context.pushNamed(
            '/video/',
            arguments: OnlineVideoPlaybackArgs(
              bangumiItem: widget.infoController.bangumiItem,
              plugin: plugin,
              title: searchItem.name,
              src: searchItem.src,
              roads: roads,
              verifiedEpisode: verified,
            ),
          ),
        );
      },
      onError: (error, stackTrace) {
        KazumiLogger().w('SourceSheet: failed to query playlist', error: error);
        KazumiDialog.showToast(message: '未能获取播放列表，请重试或选择其他结果');
      },
    );
  }

  void _showAliasPicker(String pluginName) {
    if (widget.infoController.bangumiItem.alias.isEmpty) {
      KazumiDialog.showToast(message: '无可用别名，试试修改检索关键词');
      return;
    }
    _showAliasPickerDialog(
      sourceName: pluginName,
      aliases: widget.infoController.bangumiItem.alias,
      onAliasSelected: (alias) => _querySource(alias, pluginName),
      onAliasesChanged: () => _collectController.updateLocalCollect(
        widget.infoController.bangumiItem,
      ),
    );
  }

  void _showCustomKeyword(String pluginName) => _showCustomKeywordDialog(
    initialKeyword: _keywordFor(pluginName),
    sourceName: pluginName,
    onSubmit: (keyword) {
      final item = widget.infoController.bangumiItem;
      if (!item.alias.contains(keyword)) {
        item.alias.add(keyword);
        _collectController.updateLocalCollect(item);
      }
      _querySource(keyword, pluginName);
    },
  );

  @override
  Widget build(BuildContext context) => Observer(
    builder: (context) {
      // Snapshot observable values here; lazy list builders are not tracked.
      final groupsByName = {
        for (final plugin in _pluginsController.pluginList)
          plugin.name: _SourceSearchGroup(
            name: plugin.name,
            keyword: _keywordFor(plugin.name),
            status:
                widget.infoController.pluginSearchStatus[plugin.name] ??
                PluginSearchStatus.pending,
            results: <SearchItem>[],
          ),
      };
      final seenBySource = <String, Set<String>>{};
      String? firstResultSource;
      // Responses follow completion order; groups keep configured order.
      for (final response in widget.infoController.pluginSearchResponseList) {
        final group = groupsByName[response.pluginName];
        if (group == null) continue;
        final seen = seenBySource.putIfAbsent(group.name, () => <String>{});
        for (final result in response.data) {
          if (seen.add(result.src)) group.results.add(result);
        }
        if (group.hasResults) firstResultSource ??= group.name;
      }
      final allGroups = groupsByName.values.toList();
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _queueProbes(allGroups),
      );
      final total = allGroups.fold<int>(
        0,
        (sum, group) => sum + group.results.length,
      );
      final checked = _probeResults.values
          .where((value) => value != null)
          .length;
      final passed = _probeResults.values
          .where((value) => value?.playable == true)
          .length;
      final searching = allGroups.any((group) => group.isSearching);
      final visibleGroups = _onlyPlayable
          ? allGroups
                .map(
                  (group) => _SourceSearchGroup(
                    name: group.name,
                    keyword: group.keyword,
                    status: group.status,
                    results: group.results
                        .where(
                          (result) =>
                              _probeResults[_resultKey(group.name, result)]
                                  ?.playable ==
                              true,
                        )
                        .toList(),
                  ),
                )
                .where((group) => group.results.isNotEmpty)
                .toList()
          : allGroups;
      return _SourceSheetView(
        onlyPlayable: _onlyPlayable,
        onOnlyPlayableChanged: (value) => setState(() => _onlyPlayable = value),
        onRetest: _resetProbes,
        probeSummary:
            '${searching ? "检索中 · " : ""}已检测 $checked/$total · $passed 个通过',
        probing: searching || checked < total,
        resultLabel: (name, result) =>
            _probeResults[_resultKey(name, result)]?.label ?? '等待或正在检测…',
        keyword: _keyword,
        groups: visibleGroups,
        firstResultSource: _onlyPlayable
            ? (visibleGroups.isEmpty ? null : visibleGroups.first.name)
            : firstResultSource,
        onSourceSearch: _showCustomKeyword,
        onSourceAliasSearch: _showAliasPicker,
        onRetry: _retry,
        onVerify: (name) =>
            _captchaFlow.start(_pluginFor(name), _keywordFor(name)),
        onOpenBrowser: _openInBrowser,
        onPlay: _openSearchItem,
        onClose: () => Navigator.of(context).pop(),
      );
    },
  );
}

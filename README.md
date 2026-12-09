# Kazumi 可播放源筛选

一个基于 [Kazumi](https://github.com/Predidit/Kazumi) 的非官方 Windows 改版，维护范围是播放源检测、起播失败处理和逐集弹幕。当前改版的源码整理于 2026 年 12 月 9 日。当前源码基于 Kazumi 提交 [61ba6d8](https://github.com/Predidit/Kazumi/commit/61ba6d8e26c32c2950a547ca966c3a8a3deec706)。

## 功能

- 播放来源逐条试播首集，通过后才显示。可以切换回全部来源。
- 正式起播失败时，尝试刷新地址和切换同一来源内的同集线路。
- 播放或切集后自动匹配对应集的公开弹幕。依次尝试巴哈姆特、B 站、腾讯视频，首次成功后使用该来源的弹幕。
- 使用 Bangumi 的公开接口处理站内搜索。

## 已知限制

首集试播会增加首次打开来源列表的等待时间。首集能播时，后续集仍可能超时。在 Windows 上，《学生会也有洞！》的 AGE 源曾出现首集通过、第 2 集起播超时的情况。同一作品第 4 集曾成功播放，且加载 1,671 条公开弹幕。这些结果会随来源和网络变化。

公开弹幕的覆盖面取决于各来源。此项目暂无弹弹play 授权。独立维护范围是本仓库的 Windows 改动，源站和弹幕平台由各自运营。

## Windows 构建

需要 Flutter 3.50.0、Visual Studio 的「使用 C++ 的桌面开发」组件、Windows SDK、WebView2，以及带 npm 的官方 Node.js 24。Flutter 在 Windows 上需要能创建插件链接，通常可通过启用 Windows 开发人员模式满足。编译须能访问 Flutter、Pub 和项目依赖。以 PowerShell 运行下列命令。

```powershell
flutter pub get
flutter build windows --release --dart-define=PLAYABLE_TEST=true
powershell -NoProfile -File scripts/package-danmaku.ps1
```

如 Node.js 的许可证不在 `node.exe` 旁，可以用 `-NodeLicense` 指定该发行包的许可证路径。

从 `build/windows/x64/runner/Release` 运行 `kazumi_playable_test.exe`。请保留同目录下的依赖和 `danmaku-service`。如果需要移动程序，请移动整个 Release 文件夹。离线启动时，在线搜索、播放来源和弹幕仍需网络。

## 回归测试

```powershell
flutter test test/episode_ref_test.dart test/local_danmaku_episode_test.dart test/danmaku_canvas_v5_test.dart test/playback_confirmation_test.dart test/episode_url_test.dart test/m3u8_parser_test.dart test/async_session_test.dart test/bangumi_search_params_test.dart test/search_parser_test.dart
npm --prefix third_party/danmaku-service ci --omit=dev
node --test third_party/danmaku-service/public-danmaku-model.test.mjs
```

播放集、线路名、错误提示和发生时间有助于复查播放失败。反馈时请省略登录凭证、带签名的播放地址和本机目录。

## 许可与来源

主程序沿用 Kazumi 的 [GPL-3.0](LICENSE)，上游资料见 [Kazumi 项目](https://github.com/Predidit/Kazumi)。保留了 [上游 README](UPSTREAM_README.md) 和第三方许可。随附的 [本地弹幕组件](third_party/danmaku-service/) 基于 huangxd-/danmu_api，遵循该组件的 [AGPL-3.0](third_party/danmaku-service/LICENSE)，本地改动记录在 [LOCAL_CHANGES.md](third_party/danmaku-service/LOCAL_CHANGES.md)。其他随附依赖保留各自的许可。

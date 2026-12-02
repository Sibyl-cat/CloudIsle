import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../providers/drive_provider.dart';

class OpenListWebPage extends ConsumerStatefulWidget {
  final String initialUrl;

  const OpenListWebPage({
    super.key,
    this.initialUrl = 'http://127.0.0.1:5244/@manage',
  });

  @override
  ConsumerState<OpenListWebPage> createState() => _OpenListWebPageState();
}

class _OpenListWebPageState extends ConsumerState<OpenListWebPage> {
  late final WebViewController _controller;
  bool _isLoading = true;
  String _pageTitle = 'OpenList 控制台';
  bool _isTipDismissed = true; // 默认防闪烁
  Timer? _syncTimer;
  bool _hasSyncedToken = false;

  static const String _tipDismissedKey = 'openlist_default_pwd_tip_dismissed_v2';

  @override
  void initState() {
    super.initState();
    _checkTipDismissed();

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (String url) {
            if (mounted) setState(() => _isLoading = true);
          },
          onPageFinished: (String url) async {
            if (mounted) {
              setState(() => _isLoading = false);
            }
            _controller.getTitle().then((title) {
              if (mounted && title != null && title.isNotEmpty) {
                setState(() => _pageTitle = title);
              }
            });
            // 自动注入本地已存的 Token，实现免密直达管理后台
            await _tryInjectExistingToken();
            await _syncTokenFromWeb();
          },
          onUrlChange: (UrlChange change) {
            _syncTokenFromWeb();
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.initialUrl));

    // 进入网页后的前 30 秒内，轻量轮询检测登录状态（一旦登录成功立即捕获 Token）
    int checkCount = 0;
    _syncTimer = Timer.periodic(const Duration(milliseconds: 1500), (timer) {
      checkCount++;
      if (_hasSyncedToken || checkCount > 20 || !mounted) {
        timer.cancel();
        return;
      }
      _syncTokenFromWeb();
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    super.dispose();
  }

  Future<void> _checkTipDismissed() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final dismissed = prefs.getBool(_tipDismissedKey) ?? false;
      if (mounted) {
        setState(() => _isTipDismissed = dismissed);
      }
    } catch (_) {}
  }

  Future<void> _dismissTip() async {
    setState(() => _isTipDismissed = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_tipDismissedKey, true);
    } catch (_) {}
  }

  /// 如果本地已持有 Token，自动注入到网页 LocalStorage 并静默刷新，免除网页二次手动登录
  Future<void> _tryInjectExistingToken() async {
    final currentAcc = ref.read(driveProvider).currentAccount;
    if (currentAcc == null || currentAcc.token.isEmpty) return;
    final token = currentAcc.token;
    try {
      await _controller.runJavaScript('''
        (function() {
          try {
            if (window.localStorage) {
              var cur = window.localStorage.getItem('token') || window.localStorage.getItem('admin_token');
              if (!cur) {
                window.localStorage.setItem('token', '$token');
                window.localStorage.setItem('admin_token', '$token');
                window.location.reload();
              }
            }
          } catch(e) {}
        })();
      ''');
    } catch (_) {}
  }

  /// 从 WebView 的 LocalStorage 中自动同步已登录的 Token 并写入持久化
  Future<void> _syncTokenFromWeb() async {
    try {
      final result = await _controller.runJavaScriptReturningResult(
        "(window.localStorage && (window.localStorage.getItem('token') || window.localStorage.getItem('admin_token'))) || ''",
      );
      String rawToken = result.toString().trim();
      if (rawToken.startsWith('"') && rawToken.endsWith('"') && rawToken.length >= 2) {
        rawToken = rawToken.substring(1, rawToken.length - 1);
      }
      if (rawToken.isNotEmpty && rawToken != 'null' && rawToken != 'undefined') {
        final currentAcc = ref.read(driveProvider).currentAccount;
        if (currentAcc != null && currentAcc.token != rawToken) {
          _hasSyncedToken = true;
          await ref.read(driveProvider.notifier).updateAccountToken(rawToken);
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('已自动同步最新管理员访问令牌，后续打开 App 将免密直达！'),
                duration: Duration(seconds: 2),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        }
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _syncTokenFromWeb();
        if (await _controller.canGoBack()) {
          await _controller.goBack();
        } else {
          if (context.mounted) {
            Navigator.of(context).pop();
          }
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: '返回',
            onPressed: () async {
              await _syncTokenFromWeb();
              if (await _controller.canGoBack()) {
                await _controller.goBack();
              } else {
                if (context.mounted) {
                  Navigator.of(context).pop();
                }
              }
            },
          ),
          title: Text(
            _pageTitle,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.sync_rounded),
              tooltip: '抓取并同步 Token 到客户端',
              onPressed: () async {
                await _syncTokenFromWeb();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('已尝试抓取并同步当前网页的登录凭据'),
                      duration: Duration(seconds: 1),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
            ),
            IconButton(
              icon: const Icon(Icons.refresh_rounded),
              tooltip: '刷新页面',
              onPressed: () => _controller.reload(),
            ),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert_rounded),
              tooltip: '更多选项',
              onSelected: (val) async {
                if (val == 'browser') {
                  final uri = Uri.parse(widget.initialUrl);
                  if (await canLaunchUrl(uri)) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                } else if (val == 'inject') {
                  await _tryInjectExistingToken();
                }
              },
              itemBuilder: (ctx) => [
                const PopupMenuItem(
                  value: 'inject',
                  child: Row(
                    children: [
                      Icon(Icons.key_rounded, size: 18),
                      SizedBox(width: 8),
                      Text('重新注入本地 Token'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: 'browser',
                  child: Row(
                    children: [
                      Icon(Icons.open_in_browser_rounded, size: 18),
                      SizedBox(width: 8),
                      Text('在系统浏览器打开'),
                    ],
                  ),
                ),
              ],
            ),
          ],
          bottom: _isLoading
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(2),
                  child: LinearProgressIndicator(
                    backgroundColor: colorScheme.surfaceContainerHighest,
                    color: colorScheme.primary,
                  ),
                )
              : null,
        ),
        body: Column(
          children: [
            // 仅在首次进入时提示一次，点击关闭后永久不再显示
            if (!_isTipDismissed)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: colorScheme.secondaryContainer.withValues(alpha: 0.7),
                  border: Border(bottom: BorderSide(color: colorScheme.outlineVariant.withValues(alpha: 0.5))),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline_rounded, size: 16, color: Colors.green),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '默认初始账号：admin  密码：admin（更改用户名密码可在后台网页直接操作）',
                        style: TextStyle(fontSize: 12, color: colorScheme.onSecondaryContainer),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      ),
                      onPressed: () {
                        Clipboard.setData(const ClipboardData(text: 'admin'));
                        _dismissTip();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已复制默认密码: admin，该提示已关闭')),
                        );
                      },
                      child: const Text('复制', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 16),
                      visualDensity: VisualDensity.compact,
                      tooltip: '关闭提示',
                      onPressed: _dismissTip,
                    ),
                  ],
                ),
              ),
            Expanded(child: WebViewWidget(controller: _controller)),
          ],
        ),
      ),
    );
  }
}

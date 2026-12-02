import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/config/app_config.dart';
import '../../../../core/mcp/mcp_service.dart';
import '../../../../core/services/openlist_manager.dart';
import '../../../mcp/presentation/pages/mcp_console_page.dart';
import '../../../navigation/presentation/providers/navigation_provider.dart';
import '../providers/drive_provider.dart';
import 'openlist_web_page.dart';

class OpenListConsolePage extends ConsumerStatefulWidget {
  const OpenListConsolePage({super.key});

  @override
  ConsumerState<OpenListConsolePage> createState() =>
      _OpenListConsolePageState();
}

class _OpenListConsolePageState extends ConsumerState<OpenListConsolePage>
    with WidgetsBindingObserver {
  List<String> _logs = [];
  bool _isLoadingLogs = true;
  Timer? _logTimer;
  bool _isOperating = false;
  KeepAliveStatus _keepAliveStatus = const KeepAliveStatus();
  bool _isApplyingShizuku = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadInitialData();
    _logTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (mounted) {
        _fetchLogs(silent: true);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _logTimer?.cancel();
    super.dispose();
  }

  /// 从 Shizuku 授权页、电池优化设置页返回时刷新保活状态（兼顾弹窗关闭后后台线程异步执行 Shell 命令的完成时机）
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _refreshKeepAliveStatus();
      Future.delayed(const Duration(milliseconds: 900), () {
        if (mounted) _refreshKeepAliveStatus();
      });
    }
  }

  Future<void> _loadInitialData() async {
    await _fetchLogs();
    await _refreshKeepAliveStatus();
    Future.delayed(const Duration(milliseconds: 2200), () {
      if (mounted) {
        _refreshKeepAliveStatus();
        if (ref.read(driveProvider).mountedStorages.isEmpty) {
          ref.read(driveProvider.notifier).refreshMountedStorages();
        }
      }
    });
  }

  Future<void> _refreshKeepAliveStatus() async {
    final st = await OpenListManager.getKeepAliveStatus();
    if (mounted) {
      setState(() => _keepAliveStatus = st);
    }
  }

  Future<void> _fetchLogs({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() => _isLoadingLogs = true);
    }
    final logs = await OpenListManager.getLogs();
    if (mounted) {
      setState(() {
        _logs = logs;
        _isLoadingLogs = false;
      });
    }
  }

  Future<void> _restartServer() async {
    setState(() => _isOperating = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await OpenListManager.stopServer();
      await Future.delayed(const Duration(milliseconds: 600));
      await OpenListManager.startServer();
      await ref
          .read(driveProvider.notifier)
          .loadCurrentDirectory(forceRefresh: true);
      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('OpenList 核心引擎已重启就绪'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('重启引擎异常: $e'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isOperating = false);
        _fetchLogs();
      }
    }
  }

  /// 一键挂载手机本地存储向导
  Future<void> _handleQuickMountPhoneStorage(BuildContext context) async {
    final hasAccess = await OpenListManager.checkAllFilesAccess();
    if (!hasAccess && context.mounted) {
      final goGrant = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.folder_shared_rounded),
              SizedBox(width: 10),
              Text('需要所有文件访问权限'),
            ],
          ),
          content: const Text(
            '要将手机内部存储 (/storage/emulated/0) 挂载到 OpenList 引擎进行浏览或局域网共享，请在接下来的系统设置中授予 CloudIsle「所有文件访问权限」。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('前往授权'),
            ),
          ],
        ),
      );
      if (goGrant == true) {
        await OpenListManager.requestAllFilesAccess();
      }
      return;
    }

    if (!context.mounted) return;
    final mountController = TextEditingController(text: '/手机内部存储');
    final pathController = TextEditingController(text: '/storage/emulated/0');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.phone_android_rounded),
            SizedBox(width: 10),
            Text('挂载本机存储'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: mountController,
              decoration: const InputDecoration(
                labelText: '在云盘中显示的挂载路径',
                hintText: '如：/手机内部存储',
                prefixIcon: Icon(Icons.drive_file_rename_outline_rounded),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: pathController,
              decoration: const InputDecoration(
                labelText: '本机真实目录路径',
                hintText: '/storage/emulated/0',
                prefixIcon: Icon(Icons.folder_open_rounded),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('立即挂载'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await ref.read(driveProvider.notifier).quickMountPhoneStorage(
              mountPath: mountController.text.trim(),
              localRootPath: pathController.text.trim(),
            );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('已成功挂载手机本地存储！'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content:
                  Text('挂载失败: ${e.toString().replaceAll("Exception: ", "")}'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  /// 原生快捷挂载 WebDAV 存储弹窗
  Future<void> _handleQuickMountWebDav(BuildContext context) async {
    final mountCtrl = TextEditingController(text: '/WebDAV网盘');
    final addrCtrl = TextEditingController();
    final userCtrl = TextEditingController();
    final pwdCtrl = TextEditingController();
    final rootCtrl = TextEditingController(text: '/');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.dns_rounded),
            SizedBox(width: 10),
            Text('挂载 WebDAV 存储'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: mountCtrl,
                decoration: const InputDecoration(
                  labelText: '挂载路径',
                  hintText: '如：/坚果云 或 /NAS',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: addrCtrl,
                decoration: const InputDecoration(
                  labelText: 'WebDAV 服务器地址',
                  hintText: 'https://dav.jianguoyun.com/dav/',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: userCtrl,
                decoration: const InputDecoration(
                  labelText: '用户名',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: pwdCtrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '密码 / 应用授权码',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: rootCtrl,
                decoration: const InputDecoration(
                  labelText: '远程根目录路径',
                  hintText: '/',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存并挂载'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      if (addrCtrl.text.trim().isEmpty) return;
      try {
        await ref.read(driveProvider.notifier).quickMountWebDav(
              mountPath: mountCtrl.text.trim(),
              address: addrCtrl.text.trim(),
              username: userCtrl.text.trim(),
              password: pwdCtrl.text,
              rootFolderPath: rootCtrl.text.trim(),
            );
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('已成功挂载 WebDAV 存储！'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content:
                  Text('挂载失败: ${e.toString().replaceAll("Exception: ", "")}'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  void _openWebConsole({String url = 'http://127.0.0.1:5244/@manage'}) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => OpenListWebPage(initialUrl: url)),
    ).then((_) {
      ref.read(driveProvider.notifier).loadCurrentDirectory(forceRefresh: true);
      _fetchLogs(silent: true);
    });
  }

  /// 弹出实时内核日志底部抽屉
  void _showLogsBottomSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final cs = Theme.of(ctx).colorScheme;
            return DraggableScrollableSheet(
              initialChildSize: 0.72,
              minChildSize: 0.45,
              maxChildSize: 0.95,
              expand: false,
              builder: (_, scrollController) {
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.terminal_rounded, color: cs.primary),
                          const SizedBox(width: 8),
                          Text(
                            '实时内核日志 (${_logs.length})',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            icon: const Icon(Icons.copy_all_rounded, size: 20),
                            tooltip: '复制全部日志',
                            onPressed: () {
                              if (_logs.isEmpty) return;
                              Clipboard.setData(
                                  ClipboardData(text: _logs.join('\n')));
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content:
                                      Text('已复制 ${_logs.length} 行日志到剪贴板'),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            },
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_sweep_rounded,
                                size: 20),
                            tooltip: '清空日志',
                            onPressed: () async {
                              await OpenListManager.clearLogs();
                              await _fetchLogs();
                              setModalState(() {});
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF14171A),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: cs.outlineVariant.withValues(alpha: 0.3),
                            ),
                          ),
                          child: _isLoadingLogs
                              ? const Center(
                                  child: CircularProgressIndicator(
                                      color: Colors.white70),
                                )
                              : _logs.isEmpty
                                  ? const Center(
                                      child: Text(
                                        '暂无内核日志记录',
                                        style: TextStyle(
                                            color: Colors.white38,
                                            fontSize: 12),
                                      ),
                                    )
                                  : ListView.builder(
                                      controller: scrollController,
                                      itemCount: _logs.length,
                                      itemBuilder: (context, idx) {
                                        final line = _logs[idx];
                                        Color textColor =
                                            const Color(0xFFD1D5DB);
                                        if (line.contains('[ERROR]') ||
                                            line.contains('error') ||
                                            line.contains('Failed')) {
                                          textColor = const Color(0xFFF87171);
                                        } else if (line.contains('[SYSTEM]')) {
                                          textColor = const Color(0xFF60A5FA);
                                        } else if (line.contains('WARN') ||
                                            line.contains('warn')) {
                                          textColor = const Color(0xFFFBBF24);
                                        } else if (line.contains('success') ||
                                            line.contains('就绪')) {
                                          textColor = const Color(0xFF34D399);
                                        }
                                        return Padding(
                                          padding: const EdgeInsets.symmetric(
                                              vertical: 1.5),
                                          child: SelectableText(
                                            line,
                                            style: TextStyle(
                                              fontFamily: 'monospace',
                                              fontSize: 11.5,
                                              height: 1.35,
                                              color: textColor,
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  /// 弹出「开源鸣谢与依赖库」底部抽屉
  void _showCreditsAndLibrariesSheet() {
    const libraries = [
      {
        'name': 'OpenList / AList Core',
        'version': 'Go Mobile Engine',
        'license': 'AGPL-3.0',
        'desc': '驱动多网盘聚合挂载、WebDAV 网关与本地文件路由的核心引擎',
        'url': 'https://github.com/alist-org/alist',
      },
      {
        'name': 'Shizuku API',
        'version': 'v13.1.5',
        'license': 'Apache-2.0',
        'desc': '由 RikkaApps 打造，提供低损耗的系统级后台防杀与特权保活支持',
        'url': 'https://github.com/RikkaApps/Shizuku',
      },
      {
        'name': 'Flutter & Material 3',
        'version': 'SDK >=3.0.0',
        'license': 'BSD-3-Clause',
        'desc': 'Google 跨平台 UI 框架与 Material You 动态色彩设计系统',
        'url': 'https://flutter.dev',
      },
      {
        'name': 'flutter_riverpod',
        'version': '^2.5.1',
        'license': 'MIT',
        'desc': '响应式状态管理与依赖注入框架',
        'url': 'https://pub.dev/packages/flutter_riverpod',
      },
      {
        'name': 'dio',
        'version': '^5.4.3+1',
        'license': 'MIT',
        'desc': '强大的 HTTP 网络请求客户端，支持流式上传、断点续传与拦截器',
        'url': 'https://pub.dev/packages/dio',
      },
      {
        'name': 'webview_flutter',
        'version': '^4.9.0',
        'license': 'BSD-3-Clause',
        'desc': '调用系统内置 WebView 内核，实现免密直达后台与在线音视频预览',
        'url': 'https://pub.dev/packages/webview_flutter',
      },
      {
        'name': 'open_filex & url_launcher',
        'version': '^4.7.0 / ^6.3.2',
        'license': 'BSD-3-Clause',
        'desc': '本地下载文件唤醒与外部第三方播放器（VLC / MX / MPV）串流调起',
        'url': 'https://pub.dev/packages/open_filex',
      },
      {
        'name': 'shared_preferences & path_provider',
        'version': '^2.5.3 / ^2.1.3',
        'license': 'BSD-3-Clause',
        'desc': '本地配置与长期访问令牌持久化存储',
        'url': 'https://pub.dev/packages/shared_preferences',
      },
    ];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          expand: false,
          builder: (_, scrollController) {
            return ListView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              children: [
                // 顶部品牌头
                Center(
                  child: Column(
                    children: [
                      Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          color: cs.primaryContainer,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Icon(
                          Icons.cloud_done_rounded,
                          size: 32,
                          color: cs.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        '${AppConfig.appName} (云屿)',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${AppConfig.fullVersion}  •  Material Design 3',
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '驻留在手机本地的私有云端岛屿 —— 集多网盘挂载、WebDAV 网关、直链解析与高速下载于一体。',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: cs.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // 特别鸣谢
                Text(
                  '特别鸣谢 (Special Thanks)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: cs.primary,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  elevation: 0,
                  color: cs.surfaceContainerLow,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      '感谢 OpenList / AList 开源社区提供的多存储聚合引擎支持，感谢 RikkaApps 团队提供的 Shizuku 特权框架，以及所有为 Flutter 生态贡献开源代码的开发者们。',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 18),

                // 开源依赖库清单
                Row(
                  children: [
                    Text(
                      '核心开源依赖库 (${libraries.length})',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: cs.primary,
                      ),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.article_outlined, size: 15),
                      label: const Text(
                        '系统完整许可证',
                        style: TextStyle(fontSize: 12),
                      ),
                      onPressed: () {
                        showLicensePage(
                          context: context,
                          applicationName: AppConfig.appName,
                          applicationVersion: AppConfig.fullVersion,
                        );
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ...libraries.map((lib) {
                  return Card(
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 8),
                    color: cs.surfaceContainerLow,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              lib['name']!,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: cs.secondaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              lib['license']!,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: cs.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '${lib['version']}  •  ${lib['desc']}',
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                      trailing: const Icon(Icons.open_in_new_rounded, size: 16),
                      onTap: () async {
                        final uri = Uri.parse(lib['url']!);
                        if (await canLaunchUrl(uri)) {
                          await launchUrl(uri,
                              mode: LaunchMode.externalApplication);
                        }
                      },
                    ),
                  );
                }),
              ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final driveState = ref.watch(driveProvider);
    final status = OpenListManager.status;
    final isRunning = status.isRunning;
    final lanWebUrl = 'http://${status.outboundIp}:${status.port}';
    final lanDavUrl = 'http://${status.outboundIp}:${status.port}/dav';

    return Scaffold(
      appBar: AppBar(
        title: const Text('引擎与控制台'),
        actions: [
          IconButton(
            icon: const Badge(
              backgroundColor: Colors.deepPurpleAccent,
              smallSize: 8,
              child: Icon(Icons.smart_toy_rounded),
            ),
            tooltip: 'AI & MCP 开放中心',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const McpConsolePage()),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.terminal_rounded),
            tooltip: '查看内核日志',
            onPressed: _showLogsBottomSheet,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: '刷新状态',
            onPressed: () {
              _fetchLogs();
              _refreshKeepAliveStatus();
              ref.read(driveProvider.notifier).refreshMountedStorages();
            },
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
        children: [
          // 1. 顶部核心状态英雄卡片 (M3 Hero Dashboard Card)
          _buildHeroStatusCard(
            context,
            colorScheme: colorScheme,
            isRunning: isRunning,
            port: status.port,
            lanWebUrl: lanWebUrl,
            lanDavUrl: lanDavUrl,
          ),
          const SizedBox(height: 12),

          // 1.5 AI Agent & MCP 开放服务状态卡片
          _buildMcpServiceCard(context, colorScheme),
          const SizedBox(height: 20),

          // 2. 存储挂载中心 (三宫格快捷挂载 + 已挂载驱动)
          _buildSectionHeader(
            colorScheme,
            icon: Icons.cloud_sync_rounded,
            title: '存储源与挂载 (${driveState.mountedStorages.length})',
            trailing: TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              icon: const Icon(Icons.tune_rounded, size: 16),
              label: const Text('网页后台管理', style: TextStyle(fontSize: 12)),
              onPressed: () => _openWebConsole(
                  url: 'http://127.0.0.1:5244/@manage/storages'),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _buildQuickMountTile(
                  colorScheme: colorScheme,
                  icon: Icons.phone_android_rounded,
                  title: '本机存储',
                  subtitle: '变身随身 NAS',
                  onTap: () => _handleQuickMountPhoneStorage(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildQuickMountTile(
                  colorScheme: colorScheme,
                  icon: Icons.dns_rounded,
                  title: 'WebDAV',
                  subtitle: '坚果云 / NAS',
                  onTap: () => _handleQuickMountWebDav(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildQuickMountTile(
                  colorScheme: colorScheme,
                  icon: Icons.add_to_drive_rounded,
                  title: '40+ 网盘',
                  subtitle: '夸克/阿里/百度',
                  onTap: () => _openWebConsole(
                      url: 'http://127.0.0.1:5244/@manage/storages/add'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _buildMountedStoragesList(colorScheme, driveState),
          const SizedBox(height: 20),

          // 3. 系统级保活与诊断工具 (M3 Grouped Settings List)
          _buildSectionHeader(
            colorScheme,
            icon: Icons.shield_outlined,
            title: '后台保活与诊断',
          ),
          const SizedBox(height: 8),
          _buildKeepAliveAndToolsCard(theme, colorScheme),
          const SizedBox(height: 20),

          // 4. 关于、开源鸣谢与依赖库卡片
          _buildSectionHeader(
            colorScheme,
            icon: Icons.favorite_border_rounded,
            title: '关于与开源致谢',
          ),
          const SizedBox(height: 8),
          _buildAboutAndCreditsCard(colorScheme),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(
    ColorScheme colorScheme, {
    required IconData icon,
    required String title,
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Icon(icon, size: 18, color: colorScheme.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          if (trailing != null) trailing,
        ],
      ),
    );
  }

  /// 1. 顶部引擎核心状态仪表盘
  Widget _buildMcpServiceCard(BuildContext context, ColorScheme colorScheme) {
    final mcpStatus = ref.watch(mcpProvider);
    final isRunning = mcpStatus.isRunning;

    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const McpConsolePage()),
        );
      },
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
            colors: [
              Colors.deepPurple.withValues(alpha: 0.08),
              Colors.indigo.withValues(alpha: 0.04),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(
            color: Colors.deepPurpleAccent.withValues(alpha: 0.25),
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.deepPurpleAccent.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.smart_toy_rounded,
                color: Colors.deepPurpleAccent,
                size: 24,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        'AI Agent & MCP 开放端口',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: isRunning
                              ? Colors.green.withValues(alpha: 0.15)
                              : Colors.grey.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          isRunning ? '端口 ${mcpStatus.port} 运行中' : '已停止',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: isRunning ? Colors.green.shade700 : Colors.grey,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    isRunning
                        ? '已装载 15 项 AI 工具 • 支持 Claude/Cursor 接入与全自动体检'
                        : '点击前往配置并开启 MCP 端口',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: Colors.grey,
              size: 22,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroStatusCard(
    BuildContext context, {
    required ColorScheme colorScheme,
    required bool isRunning,
    required int port,
    required String lanWebUrl,
    required String lanDavUrl,
  }) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colorScheme.primaryContainer.withValues(alpha: 0.65),
            colorScheme.secondaryContainer.withValues(alpha: 0.45),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: colorScheme.primary.withValues(alpha: 0.2),
        ),
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: colorScheme.surface.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  isRunning
                      ? Icons.cloud_done_rounded
                      : Icons.cloud_off_rounded,
                  color: isRunning ? Colors.green : colorScheme.error,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            isRunning ? 'OpenList 核心运行中' : '核心引擎已停止',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: isRunning
                                ? Colors.green.withValues(alpha: 0.15)
                                : colorScheme.errorContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            ':$port',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color:
                                  isRunning ? Colors.green : colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _keepAliveStatus.keepAliveApplied
                          ? 'Shizuku 特权保活已激活 • 局域网网关就绪'
                          : '前台常驻服务保护中 • 数据库实时双备份',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (_isOperating)
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                IconButton.filledTonal(
                  tooltip: '重启核心引擎',
                  icon: const Icon(Icons.restart_alt_rounded, size: 20),
                  onPressed: _restartServer,
                ),
            ],
          ),
          const SizedBox(height: 16),

          // 双列局域网与 WebDAV 网关磁贴
          Row(
            children: [
              Expanded(
                child: _buildGatewayMiniCard(
                  colorScheme: colorScheme,
                  icon: Icons.language_rounded,
                  label: '局域网网页后台',
                  url: lanWebUrl,
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: lanWebUrl));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('已复制局域网管理地址: $lanWebUrl'),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildGatewayMiniCard(
                  colorScheme: colorScheme,
                  icon: Icons.folder_shared_rounded,
                  label: 'WebDAV 挂载点',
                  url: lanDavUrl,
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: lanDavUrl));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('已复制 WebDAV 地址: $lanDavUrl'),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // 底部快捷控制栏
          Row(
            children: [
              Icon(Icons.key_rounded,
                  size: 14, color: colorScheme.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '初始凭证: admin / admin',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                ),
                onPressed: () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('重置管理员密码？'),
                      content: const Text(
                        '管理员密码将被重置为 admin。局域网内的其他设备也可使用该密码登录网页后台，建议重置后尽快在后台修改为强密码。',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('取消'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('确认重置'),
                        ),
                      ],
                    ),
                  );
                  if (confirmed != true || !context.mounted) return;
                  final success =
                      await OpenListManager.setAdminPassword('admin');
                  if (success && context.mounted) {
                    await ref
                        .read(driveProvider.notifier)
                        .loginWithAdminPassword('admin');
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('已重置管理员密码为 admin 并同步登录令牌！'),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  }
                },
                child: const Text(
                  '重置密码',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 6),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                ),
                icon: const Icon(Icons.open_in_new_rounded, size: 15),
                label: const Text('进入后台', style: TextStyle(fontSize: 12)),
                onPressed: () => _openWebConsole(),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGatewayMiniCard({
    required ColorScheme colorScheme,
    required IconData icon,
    required String label,
    required String url,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: colorScheme.surface.withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 15, color: colorScheme.primary),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Icon(Icons.copy_rounded,
                    size: 13, color: colorScheme.onSurfaceVariant),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              url.replaceFirst('http://', ''),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 2. 三宫格快捷挂载磁贴
  Widget _buildQuickMountTile({
    required ColorScheme colorScheme,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer.withValues(alpha: 0.7),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 19, color: colorScheme.primary),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 10.5,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 已挂载驱动列表
  Widget _buildMountedStoragesList(
      ColorScheme colorScheme, DriveState driveState) {
    if (driveState.mountedStorages.isEmpty) {
      return Card(
        elevation: 0,
        color: colorScheme.surfaceContainerLowest,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(Icons.info_outline_rounded,
                  color: colorScheme.primary, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '尚未挂载存储源，点击上方三宫格可快速挂载本机或网盘。',
                  style: TextStyle(
                      fontSize: 12, color: colorScheme.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      child: Column(
        children: List.generate(driveState.mountedStorages.length, (idx) {
          final storage = driveState.mountedStorages[idx];
          final id = (storage['id'] as num?)?.toInt();
          final mountPath = storage['mount_path']?.toString() ?? '/';
          final driver = storage['driver']?.toString() ?? 'Storage';
          final statusStr = storage['status']?.toString() ?? 'work';
          final remark = storage['remark']?.toString() ?? '';
          final isWork =
              statusStr.toLowerCase() == 'work' || statusStr.isEmpty;

          return Column(
            children: [
              if (idx > 0)
                Divider(
                  height: 1,
                  indent: 52,
                  color: colorScheme.outlineVariant.withValues(alpha: 0.4),
                ),
              ListTile(
                dense: true,
                leading: CircleAvatar(
                  radius: 17,
                  backgroundColor: isWork
                      ? Colors.green.withValues(alpha: 0.12)
                      : Colors.orange.withValues(alpha: 0.15),
                  child: Icon(
                    isWork
                        ? Icons.check_circle_rounded
                        : Icons.warning_amber_rounded,
                    color: isWork ? Colors.green : Colors.orange,
                    size: 18,
                  ),
                ),
                title: Text(
                  remark.isNotEmpty ? '$remark ($driver)' : driver,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 13),
                ),
                subtitle: Text(
                  '$mountPath  •  $statusStr',
                  style: TextStyle(
                      fontSize: 11.5, color: colorScheme.onSurfaceVariant),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.folder_open_rounded, size: 19),
                      tooltip: '浏览此目录',
                      visualDensity: VisualDensity.compact,
                      onPressed: () {
                        ref
                            .read(driveProvider.notifier)
                            .jumpToPath(mountPath);
                        if (Navigator.canPop(context)) {
                          Navigator.pop(context);
                        } else {
                          ref.read(navigationIndexProvider.notifier).state = 0;
                        }
                      },
                    ),
                    if (id != null)
                      IconButton(
                        icon: Icon(Icons.delete_outline_rounded,
                            size: 19, color: colorScheme.error),
                        tooltip: '移除挂载',
                        visualDensity: VisualDensity.compact,
                        onPressed: () async {
                          await ref
                              .read(driveProvider.notifier)
                              .removeMountedStorage(id);
                        },
                      ),
                  ],
                ),
              ),
            ],
          );
        }),
      ),
    );
  }

  /// 3. 保活与系统诊断分组卡片
  Widget _buildKeepAliveAndToolsCard(
      ThemeData theme, ColorScheme colorScheme) {
    final shizukuActive = _keepAliveStatus.keepAliveApplied;
    final batteryIgnored = _keepAliveStatus.batteryOptimizationIgnored;

    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      child: Column(
        children: [
          // Shizuku 特权保活
          ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            leading: CircleAvatar(
              backgroundColor: colorScheme.primaryContainer,
              child: Icon(Icons.bolt_rounded,
                  color: colorScheme.onPrimaryContainer, size: 20),
            ),
            title: const Text(
              'Shizuku / Root 特权级防杀',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              shizukuActive
                  ? '已锁定 ACTIVE 待机桶并写入 Doze 免休眠白名单'
                  : '解除国产 ROM 后台冻结，保持 WebDAV 长期在线',
              style:
                  TextStyle(fontSize: 11.5, color: colorScheme.onSurfaceVariant),
            ),
            trailing: FilledButton.tonal(
              style: FilledButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(64, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: _isApplyingShizuku
                  ? null
                  : () async {
                      setState(() => _isApplyingShizuku = true);
                      final res =
                          await OpenListManager.applyShizukuKeepAlive();
                      await _refreshKeepAliveStatus();
                      await _fetchLogs(silent: true);
                      if (mounted) {
                        setState(() => _isApplyingShizuku = false);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(res['message']?.toString() ?? ''),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                      }
                    },
              child: Text(
                shizukuActive ? '已激活' : '激活',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
          Divider(
            height: 1,
            indent: 64,
            color: colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),

          // 电池优化白名单
          ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
            leading: CircleAvatar(
              backgroundColor: colorScheme.secondaryContainer,
              child: Icon(
                batteryIgnored
                    ? Icons.battery_charging_full_rounded
                    : Icons.battery_saver_rounded,
                color: colorScheme.onSecondaryContainer,
                size: 20,
              ),
            ),
            title: const Text(
              '系统电池优化白名单',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              batteryIgnored ? '已加入系统后台无限制白名单' : '防止熄屏后下载与网盘引擎被系统挂起',
              style:
                  TextStyle(fontSize: 11.5, color: colorScheme.onSurfaceVariant),
            ),
            trailing: OutlinedButton(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(64, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              onPressed: () async {
                await OpenListManager.requestIgnoreBatteryOptimizations();
                await Future.delayed(const Duration(seconds: 1));
                await _refreshKeepAliveStatus();
              },
              child: Text(
                batteryIgnored ? '已开启' : '去开启',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ),
          Divider(
            height: 1,
            indent: 64,
            color: colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),

          // 实时内核日志抽屉入口
          ListTile(
            leading: CircleAvatar(
              backgroundColor: colorScheme.tertiaryContainer,
              child: Icon(Icons.terminal_rounded,
                  color: colorScheme.onTertiaryContainer, size: 19),
            ),
            title: const Text(
              '内核运行日志 (Console Logs)',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              _logs.isEmpty
                  ? '点击打开终端查看实时运行日志'
                  : _logs.last,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontFamily: 'monospace',
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _showLogsBottomSheet,
          ),
        ],
      ),
    );
  }

  /// 4. 关于、开源鸣谢与依赖库卡片
  Widget _buildAboutAndCreditsCard(ColorScheme colorScheme) {
    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      child: Column(
        children: [
          ListTile(
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(Icons.cloud_done_rounded,
                  color: colorScheme.onPrimaryContainer, size: 22),
            ),
            title: const Text(
              '${AppConfig.appName} (云屿)',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            subtitle: Text(
              '${AppConfig.fullVersion}  •  Google Material Design 3',
              style: TextStyle(
                fontSize: 11.5,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Divider(
            height: 1,
            indent: 64,
            color: colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
          ListTile(
            leading: CircleAvatar(
              backgroundColor: colorScheme.secondaryContainer,
              child: Icon(Icons.auto_awesome_rounded,
                  color: colorScheme.onSecondaryContainer, size: 19),
            ),
            title: const Text(
              '开源鸣谢与依赖库清单',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '致谢 OpenList / AList、Shizuku 与 Flutter 开源生态',
              style: TextStyle(
                fontSize: 11.5,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: _showCreditsAndLibrariesSheet,
          ),
          Divider(
            height: 1,
            indent: 64,
            color: colorScheme.outlineVariant.withValues(alpha: 0.4),
          ),
          ListTile(
            leading: CircleAvatar(
              backgroundColor: colorScheme.surfaceContainerHighest,
              child: Icon(Icons.gavel_rounded,
                  color: colorScheme.onSurfaceVariant, size: 19),
            ),
            title: const Text(
              '开源软件许可证 (Open Source Licenses)',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              '查看所有第三方组件完整开源协议文本',
              style: TextStyle(
                fontSize: 11.5,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () {
              showLicensePage(
                context: context,
                applicationName: AppConfig.appName,
                applicationVersion: AppConfig.fullVersion,
              );
            },
          ),
        ],
      ),
    );
  }
}

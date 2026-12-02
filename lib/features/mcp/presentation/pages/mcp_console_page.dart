import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/mcp/mcp_server.dart';
import '../../../../core/mcp/mcp_service.dart';
import '../../../../core/mcp/mcp_tool_registry.dart';
import '../../../../core/services/openlist_manager.dart';

class McpConsolePage extends ConsumerStatefulWidget {
  const McpConsolePage({super.key});

  @override
  ConsumerState<McpConsolePage> createState() => _McpConsolePageState();
}

class _McpConsolePageState extends ConsumerState<McpConsolePage> {
  final ScrollController _logScrollController = ScrollController();
  StreamSubscription? _logSub;
  final List<String> _logs = [];

  bool _isDiagnosing = false;
  Map<String, dynamic>? _healthReport;

  bool _showToken = false;

  @override
  void initState() {
    super.initState();
    _logs.addAll(McpServer.instance.recentLogs);
    _logSub = McpServer.instance.activityLogStream.listen((log) {
      if (mounted) {
        setState(() {
          _logs.add(log);
          if (_logs.length > 200) {
            _logs.removeAt(0);
          }
        });
        _scrollToBottom();
      }
    });
  }

  @override
  void dispose() {
    _logSub?.cancel();
    _logScrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logScrollController.hasClients) {
        _logScrollController.animateTo(
          _logScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _runHealthCheck() async {
    setState(() {
      _isDiagnosing = true;
      _healthReport = null;
    });

    try {
      final res = await McpToolRegistry.executeTool('diag_check_health', const {});
      if (res['content'] is List && (res['content'] as List).isNotEmpty) {
        final text = res['content'][0]['text']?.toString() ?? '{}';
        final parsed = jsonDecode(text) as Map<String, dynamic>;
        if (mounted) {
          setState(() {
            _healthReport = parsed;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('体检执行失败: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isDiagnosing = false);
      }
    }
  }

  void _copyToClipboard(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已复制 $label 到剪贴板'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showConfigExportDialog(String sseUrl, String token, bool requireAuth) {
    final claudeConfig = {
      'mcpServers': {
        'cloudIsle': {
          'url': sseUrl,
          if (requireAuth)
            'headers': {
              'Authorization': 'Bearer $token',
            },
        }
      }
    };
    final claudeJsonStr =
        const JsonEncoder.withIndent('  ').convert(claudeConfig);

    final rpcUrl = sseUrl.endsWith('/sse')
        ? '${sseUrl.substring(0, sseUrl.length - 4)}/mcp'
        : '$sseUrl/mcp';
    const sampleBody =
        '{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}';
    final curlCmd = requireAuth
        ? 'curl -X POST "$rpcUrl" -H "Content-Type: application/json" -H "Authorization: Bearer $token" -d \'$sampleBody\''
        : 'curl -X POST "$rpcUrl" -H "Content-Type: application/json" -d \'$sampleBody\'';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return DefaultTabController(
          length: 2,
          child: Container(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.75,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(Icons.integration_instructions_rounded,
                        color: Colors.deepPurpleAccent),
                    const SizedBox(width: 8),
                    Text(
                      'AI 客户端一键配置导出',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '将以下配置填入 Claude Desktop 或 Cursor，即可让 AI 助手直接连接管理网盘：',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.grey,
                      ),
                ),
                const SizedBox(height: 12),
                TabBar(
                  labelColor: Theme.of(context).colorScheme.primary,
                  unselectedLabelColor: Colors.grey,
                  indicatorColor: Theme.of(context).colorScheme.primary,
                  tabs: const [
                    Tab(text: 'Claude Desktop / Cursor'),
                    Tab(text: 'cURL 命令行自测'),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: TabBarView(
                    children: [
                      // Tab 1: Claude & Cursor JSON
                      SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: Colors.grey.withValues(alpha: 0.2)),
                              ),
                              child: SelectableText(
                                claudeJsonStr,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: () {
                                _copyToClipboard(
                                    claudeJsonStr, 'Claude/Cursor MCP 配置');
                                Navigator.pop(ctx);
                              },
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              label: const Text('复制 Claude / Cursor 配置 JSON'),
                            ),
                          ],
                        ),
                      ),
                      // Tab 2: cURL
                      SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                    color: Colors.grey.withValues(alpha: 0.2)),
                              ),
                              child: SelectableText(
                                curlCmd,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: () {
                                _copyToClipboard(curlCmd, 'cURL 命令');
                                Navigator.pop(ctx);
                              },
                              icon: const Icon(Icons.terminal_rounded, size: 18),
                              label: const Text('复制 cURL 命令'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(mcpProvider);
    final notifier = ref.read(mcpProvider.notifier);
    final config = notifier.config;

    final outboundIp = OpenListManager.status.outboundIp;
    final lanSseUrl = outboundIp.isNotEmpty && outboundIp != '127.0.0.1'
        ? 'http://$outboundIp:${config.port}/sse'
        : 'http://127.0.0.1:${config.port}/sse';
    final localSseUrl = 'http://127.0.0.1:${config.port}/sse';

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI Agent & MCP 开放中心'),
        actions: [
          IconButton(
            tooltip: '重启 MCP 服务',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              final ok = await notifier.restartServer();
              if (mounted) {
                messenger.showSnackBar(
                  SnackBar(
                    content: Text(ok ? 'MCP 服务已成功重启' : 'MCP 服务重启失败'),
                    duration: const Duration(seconds: 2),
                  ),
                );
              }
            },
          ),
          IconButton(
            tooltip: '清空日志',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: () {
              setState(() {
                _logs.clear();
              });
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          // 1. 运行状态卡片
          _buildStatusBanner(context, status, config, notifier),
          const SizedBox(height: 16),

          // 2. 连接端点与配置导出卡片
          _buildConnectionCard(
            context,
            localSseUrl: localSseUrl,
            lanSseUrl: lanSseUrl,
            config: config,
            notifier: notifier,
          ),
          const SizedBox(height: 16),

          // 3. AI 自动体检卡片
          _buildHealthCheckCard(context),
          const SizedBox(height: 16),

          // 4. 核心能力与工具集 (15 项 MCP Tools)
          _buildToolsAccordion(context),
          const SizedBox(height: 16),

          // 5. 实时调用与活动日志
          _buildLiveLogCard(context),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildStatusBanner(
    BuildContext context,
    McpServerStatus status,
    McpConfig config,
    McpNotifier notifier,
  ) {
    final theme = Theme.of(context);
    final isRunning = status.isRunning;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isRunning
              ? Colors.green.withValues(alpha: 0.35)
              : Colors.grey.withValues(alpha: 0.2),
          width: 1.5,
        ),
      ),
      color: isRunning
          ? Colors.green.withValues(alpha: 0.06)
          : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isRunning ? Colors.green : Colors.grey,
                    boxShadow: isRunning
                        ? [
                            BoxShadow(
                              color: Colors.green.withValues(alpha: 0.6),
                              blurRadius: 8,
                              spreadRadius: 2,
                            )
                          ]
                        : null,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  isRunning ? 'MCP 服务运行中 (Ready)' : 'MCP 服务已停止',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: isRunning ? Colors.green.shade700 : Colors.grey,
                  ),
                ),
                const Spacer(),
                Switch(
                  value: config.enabled,
                  activeThumbColor: Colors.green,
                  onChanged: (val) {
                    notifier.toggleEnabled(val);
                  },
                ),
              ],
            ),
            const Divider(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _buildStatItem('监听端口', '${status.port}', Icons.numbers_rounded),
                _buildStatItem('活跃客户端', '${status.activeSessions}',
                    Icons.devices_other_rounded),
                _buildStatItem(
                    '累计请求', '${status.totalRequests}', Icons.call_made_rounded),
                _buildStatItem(
                    '已运行', status.uptimeString, Icons.timer_outlined),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatItem(String label, String value, IconData icon) {
    return Column(
      children: [
        Icon(icon, size: 20, color: Colors.grey),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Colors.grey),
        ),
      ],
    );
  }

  Widget _buildConnectionCard(
    BuildContext context, {
    required String localSseUrl,
    required String lanSseUrl,
    required McpConfig config,
    required McpNotifier notifier,
  }) {
    final theme = Theme.of(context);

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.grey.withValues(alpha: 0.18)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '连接接入点 (Endpoints)',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _showConfigExportDialog(
                    lanSseUrl,
                    config.authToken,
                    config.requireAuth,
                  ),
                  icon: const Icon(Icons.share_outlined, size: 16),
                  label: const Text('一键导出配置'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildUrlRow('本机 SSE 地址', localSseUrl),
            const SizedBox(height: 8),
            _buildUrlRow('局域网 SSE 地址', lanSseUrl),
            const Divider(height: 24),
            Row(
              children: [
                const Icon(Icons.security_rounded,
                    size: 18, color: Colors.orangeAccent),
                const SizedBox(width: 8),
                const Text(
                  '访问鉴权 Token (Bearer)',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
                const Spacer(),
                Text(
                  config.requireAuth ? '已开启鉴权' : '免密访问 (仅限局域网/本机)',
                  style: TextStyle(
                    fontSize: 11,
                    color: config.requireAuth ? Colors.orange : Colors.grey,
                  ),
                ),
                Switch(
                  value: config.requireAuth,
                  onChanged: (val) {
                    notifier.toggleRequireAuth(val);
                  },
                ),
              ],
            ),
            if (config.requireAuth) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _showToken
                            ? config.authToken
                            : '•' * config.authToken.length,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        _showToken
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        size: 18,
                      ),
                      onPressed: () {
                        setState(() => _showToken = !_showToken);
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      tooltip: '复制 Token',
                      onPressed: () {
                        _copyToClipboard(config.authToken, '鉴权 Token');
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.autorenew_rounded, size: 18),
                      tooltip: '重新生成 Token',
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final newToken = await notifier.regenerateToken();
                        if (mounted) {
                          messenger.showSnackBar(
                            SnackBar(
                                content: Text('已重新生成 Token: $newToken')),
                          );
                        }
                      },
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildUrlRow(String label, String url) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Text(
            '$label: ',
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
          Expanded(
            child: Text(
              url,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.copy_rounded, size: 16),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () => _copyToClipboard(url, label),
          ),
        ],
      ),
    );
  }

  Widget _buildHealthCheckCard(BuildContext context) {
    final theme = Theme.of(context);
    final report = _healthReport;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.deepPurpleAccent.withValues(alpha: 0.2)),
      ),
      color: Colors.deepPurpleAccent.withValues(alpha: 0.04),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.health_and_safety_outlined,
                    color: Colors.deepPurpleAccent),
                const SizedBox(width: 8),
                Text(
                  'AI 全自动体检与自愈诊断 (Health Diagnostics)',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '一键通过内部探针检测本地 5244 引擎连通性、API 延迟、Token 状态、挂载驱动及后台保活健康度。',
              style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey),
            ),
            const SizedBox(height: 12),
            Center(
              child: FilledButton.icon(
                onPressed: _isDiagnosing ? null : _runHealthCheck,
                icon: _isDiagnosing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.play_arrow_rounded),
                label: Text(_isDiagnosing ? '正在执行全项体检...' : '开始全自动体检'),
              ),
            ),
            if (report != null) ...[
              const Divider(height: 24),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: (report['health_score'] as int? ?? 0) >= 80
                          ? Colors.green.withValues(alpha: 0.12)
                          : Colors.orange.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${report['health_score'] ?? 0}',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: (report['health_score'] as int? ?? 0) >= 80
                            ? Colors.green.shade700
                            : Colors.orange.shade800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '综合健康评分: ${report['rating'] ?? ''}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          '体检耗时: ${report['check_duration_ms'] ?? 0}ms',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if ((report['suggestions'] as List?)?.isNotEmpty == true) ...[
                const SizedBox(height: 10),
                const Text(
                  '💡 优化建议：',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
                const SizedBox(height: 4),
                ...((report['suggestions'] as List).map(
                  (s) => Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 2),
                    child: Text(
                      '• $s',
                      style: const TextStyle(fontSize: 12, color: Colors.black87),
                    ),
                  ),
                )),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildToolsAccordion(BuildContext context) {
    final tools = McpToolRegistry.getAllTools();

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.grey.withValues(alpha: 0.18)),
      ),
      child: ExpansionTile(
        initiallyExpanded: false,
        leading: const Icon(Icons.build_circle_outlined, color: Colors.blueAccent),
        title: Text(
          '已装载 MCP 核心工具集 (${tools.length} 项)',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        subtitle: const Text(
          '支持外部 AI 调用的网盘管理、搜索、诊断与混沌测试工具',
          style: TextStyle(fontSize: 11, color: Colors.grey),
        ),
        children: tools.map((t) {
          return ListTile(
            dense: true,
            leading: const Icon(Icons.check_circle_outline,
                size: 18, color: Colors.green),
            title: Text(
              t.name,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
              ),
            ),
            subtitle: Text(
              t.description,
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildLiveLogCard(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.grey.withValues(alpha: 0.18)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.history_rounded, size: 20, color: Colors.teal),
                const SizedBox(width: 8),
                const Text(
                  '实时 MCP 调用与活动监视',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const Spacer(),
                Text(
                  '最新 ${_logs.length} 条',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              height: 180,
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E1E),
                borderRadius: BorderRadius.circular(10),
              ),
              child: _logs.isEmpty
                ? const Center(
                    child: Text(
                      '暂无外部 AI 调用活动，等待连接中...',
                      style: TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                  )
                : ListView.builder(
                    controller: _logScrollController,
                    itemCount: _logs.length,
                    itemBuilder: (ctx, idx) {
                      final item = _logs[idx];
                      Color logColor = Colors.greenAccent;
                      if (item.contains('❌') || item.contains('error')) {
                        logColor = Colors.redAccent;
                      } else if (item.contains('⚠️') || item.contains('warn')) {
                        logColor = Colors.amberAccent;
                      } else if (item.contains('🔌') || item.contains('SSE')) {
                        logColor = Colors.lightBlueAccent;
                      }
                      return Text(
                        item,
                        style: TextStyle(
                          color: logColor,
                          fontSize: 11,
                          fontFamily: 'monospace',
                        ),
                      );
                    },
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

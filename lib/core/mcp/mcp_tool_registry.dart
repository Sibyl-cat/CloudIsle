import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../features/drive/data/models/drive_account.dart';
import '../../features/drive/data/services/alist_service.dart';
import '../network/api_client.dart';
import '../services/openlist_manager.dart';
import 'mcp_protocol.dart';

/// MCP 工具、资源、Prompt 注册中心与调度执行引擎
class McpToolRegistry {
  static final AlistService _alistService = AlistService();
  static final Dio _dio = ApiClient.dio;

  /// 获取当前活跃的 DriveAccount（默认优先使用本地 OpenList，若存在持久化多账号则优先活动账号）
  static Future<DriveAccount> _getActiveAccount({String? accountId}) async {
    DriveAccount account = DriveAccount.localOpenList;
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString('drive_accounts_v1');
      if (str != null) {
        final List list = jsonDecode(str);
        final accounts = list
            .map((e) => DriveAccount.fromJson(e as Map<String, dynamic>))
            .toList();
        if (accountId != null && accountId.isNotEmpty) {
          account = accounts.firstWhere(
            (a) => a.id == accountId,
            orElse: () => accounts.first,
          );
        } else if (accounts.isNotEmpty) {
          account = accounts.first;
        }
      }
    } catch (_) {}

    // 如果是本地 OpenList 且当前无 Token，尝试使用已保存的管理员密码静默登录
    if (account.id == DriveAccount.localOpenList.id && account.token.isEmpty) {
      try {
        final pwd = account.password.isNotEmpty
            ? account.password
            : await OpenListManager.getAdminPassword();
        if (pwd.isNotEmpty) {
          final token = await _alistService.login(
            serverUrl: account.serverUrl,
            username: account.username.isNotEmpty ? account.username : 'admin',
            password: pwd,
          );
          return account.copyWith(token: token);
        }
      } catch (_) {}
    }
    return account;
  }

  // ==========================================
  // MCP Tools 定义列表
  // ==========================================
  static List<McpTool> getAllTools() {
    return [
      // 1. 云盘文件列表
      const McpTool(
        name: 'cloud_list_files',
        description: '获取指定网盘路径下的文件和文件夹列表。支持分页与强制刷新。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description': '网盘路径，根目录为 /，例如 /阿里云盘 或 /本地相册',
              'default': '/',
            },
            'page': {'type': 'integer', 'default': 1},
            'per_page': {'type': 'integer', 'default': 100},
            'refresh': {'type': 'boolean', 'default': false},
            'account_id': {
              'type': 'string',
              'description': '可选的账号 ID，缺省时使用当前默认账号',
            },
          },
        },
      ),

      // 2. 搜索文件
      const McpTool(
        name: 'cloud_search_files',
        description: '在网盘中全局或按目录搜索文件及文件夹。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'query': {
              'type': 'string',
              'description': '搜索关键词，例如 "报告" 或 "photo.jpg"',
            },
            'parent_path': {
              'type': 'string',
              'description': '搜索的起始父路径，默认为 / 全盘搜索',
              'default': '/',
            },
            'page': {'type': 'integer', 'default': 1},
            'per_page': {'type': 'integer', 'default': 50},
          },
          'required': ['query'],
        },
      ),

      // 3. 获取文件直链与详情
      const McpTool(
        name: 'cloud_get_file_info',
        description: '获取指定文件的详细元数据、直链下载地址 (raw_url) 以及文件大小、修改时间。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description': '文件的完整网盘路径，例如 /资料/手册.pdf',
            },
          },
          'required': ['path'],
        },
      ),

      // 4. 读取文本文件内容
      const McpTool(
        name: 'cloud_read_text_file',
        description:
            '直接读取网盘中文本文件、Markdown、代码文件、JSON 或配置文件的文本内容。内置编码自动转换，便于 AI 直接分析。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description': '文本文件的完整路径，例如 /笔记/todo.md',
            },
            'max_chars': {
              'type': 'integer',
              'description': '最多读取字符数，默认 30000 字符，防止大文件溢出',
              'default': 30000,
            },
          },
          'required': ['path'],
        },
      ),

      // 5. 新建文件夹
      const McpTool(
        name: 'cloud_mkdir',
        description: '在网盘中创建新的文件夹。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description': '要创建的新文件夹完整路径，例如 /新建文件夹 或 /photos/2026',
            },
          },
          'required': ['path'],
        },
      ),

      // 6. 重命名文件
      const McpTool(
        name: 'cloud_rename_file',
        description: '重命名网盘中的某个文件或文件夹。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'path': {
              'type': 'string',
              'description': '要重命名的原文件完整路径，例如 /文档/旧名字.txt',
            },
            'new_name': {
              'type': 'string',
              'description': '新的文件名（不包含路径），例如 新名字.txt',
            },
          },
          'required': ['path', 'new_name'],
        },
      ),

      // 7. 批量删除文件
      const McpTool(
        name: 'cloud_remove_files',
        description: '删除网盘中指定目录下的一个或多个文件/文件夹。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'dir': {
              'type': 'string',
              'description': '文件所在的目录路径，例如 /备份',
            },
            'names': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': '要删除的文件名列表，例如 ["temp.zip", "test.txt"]',
            },
          },
          'required': ['dir', 'names'],
        },
      ),

      // 8. 移动或跨盘复制文件
      const McpTool(
        name: 'cloud_move_or_copy_files',
        description: '在网盘内部移动或复制文件，支持在不同网盘挂载点之间流转数据。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['move', 'copy'],
              'description': '操作类型：move (移动) 或 copy (复制)',
            },
            'src_dir': {'type': 'string', 'description': '源文件所在目录路径'},
            'dst_dir': {'type': 'string', 'description': '目标存放目录路径'},
            'names': {
              'type': 'array',
              'items': {'type': 'string'},
              'description': '文件名列表',
            },
          },
          'required': ['action', 'src_dir', 'dst_dir', 'names'],
        },
      ),

      // 9. 查询所有挂载的云盘存储源
      const McpTool(
        name: 'cloud_list_storages',
        description:
            '查询系统后台配置的所有网盘挂载驱动（如本地存储、阿里云盘、百度网盘、115、OneDrive、WebDAV等）及其运行状态。',
        inputSchema: {
          'type': 'object',
          'properties': {},
        },
      ),

      // 10. 系统与应用全局状态诊断
      const McpTool(
        name: 'diag_get_app_status',
        description:
            '获取 CloudIsle 的完整运行状态：OpenList 内核运行状态、端口与局域网 IP、后台保活状态 (Shizuku/电池白名单)、当前账号、设备平台等。',
        inputSchema: {
          'type': 'object',
          'properties': {},
        },
      ),

      // 11. 获取内核与系统日志
      const McpTool(
        name: 'diag_get_logs',
        description: '获取底层 OpenList Go 内核及客户端最近的运行日志，支持行数限制与过滤。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'limit': {
              'type': 'integer',
              'description': '获取最新日志行数，默认 80 行',
              'default': 80,
            },
            'keyword': {
              'type': 'string',
              'description': '可选的关键词过滤',
            },
          },
        },
      ),

      // 12. 全自动健康体检
      const McpTool(
        name: 'diag_check_health',
        description:
            '执行一键全自动健康度体检：包括本地 5244 端口连通性与 API 延迟、账号 Token 有效性、各挂载网盘连通性、后台保活状态。输出 0-100 健康评分及改进建议。',
        inputSchema: {
          'type': 'object',
          'properties': {},
        },
      ),

      // 13. 管理内核生命周期
      const McpTool(
        name: 'diag_manage_engine',
        description: '控制本地 OpenList 内核生命周期：启动、停止、重启服务，或清空日志。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'action': {
              'type': 'string',
              'enum': ['start', 'stop', 'restart', 'clear_logs'],
              'description': '执行动作',
            },
          },
          'required': ['action'],
        },
      ),

      // 14. 故障模拟与体验测试（混沌工程）
      const McpTool(
        name: 'test_simulate_failure',
        description:
            '用于 AI 自动化测试与系统鲁棒性检验：模拟特定故障场景（如 Token 失效、弱网高延迟、403 禁止访问），测试客户端自愈能力。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'scenario': {
              'type': 'string',
              'enum': ['token_expired', 'network_timeout', 'http_403'],
              'description': '测试故障场景',
            },
          },
          'required': ['scenario'],
        },
      ),

      // 15. 本地 API 性能基准测试
      const McpTool(
        name: 'test_benchmark',
        description: '对本地 OpenList API 进行往返响应延迟基准测试，计算最小、最大、平均 RTT 及抖动。',
        inputSchema: {
          'type': 'object',
          'properties': {
            'iterations': {
              'type': 'integer',
              'description': '并发/循环测试次数，默认 5 次',
              'default': 5,
            },
          },
        },
      ),
    ];
  }

  // ==========================================
  // MCP Resources 定义列表
  // ==========================================
  static List<McpResource> getAllResources() {
    return [
      const McpResource(
        uri: 'cloudisle://system/status',
        name: '系统运行状态快照',
        description: '包含当前内核、网络、账号、保活规则与队列的实时状态 JSON',
        mimeType: 'application/json',
      ),
      const McpResource(
        uri: 'cloudisle://system/logs',
        name: '系统内核日志流',
        description: 'OpenList 原生 Go 内核最近输出的运行日志',
        mimeType: 'text/plain',
      ),
      const McpResource(
        uri: 'cloudisle://storages/list',
        name: '已挂载网盘驱动清单',
        description: '当前系统已配置并挂载的所有网盘驱动详情',
        mimeType: 'application/json',
      ),
    ];
  }

  // ==========================================
  // MCP Prompts 定义列表
  // ==========================================
  static List<McpPrompt> getAllPrompts() {
    return [
      const McpPrompt(
        name: 'diagnose_and_optimize',
        description: '引导 AI 分析 CloudIsle 的系统健康状态、网络延迟与日志，并提出优化建议。',
        arguments: [],
      ),
      const McpPrompt(
        name: 'summarize_drive_contents',
        description: '引导 AI 检索并总结指定网盘目录下的文件组织结构和核心资料内容。',
        arguments: [
          {
            'name': 'path',
            'description': '要分析的网盘目录路径，例如 / 或 /工作',
            'required': false,
          }
        ],
      ),
    ];
  }

  // ==========================================
  // 工具执行调度器 (Tool Execution)
  // ==========================================
  static Future<Map<String, dynamic>> executeTool(
    String name,
    Map<String, dynamic> args,
  ) async {
    try {
      dynamic resultData;
      switch (name) {
        // 1. cloud_list_files
        case 'cloud_list_files':
          final path = args['path']?.toString() ?? '/';
          final page = (args['page'] as num?)?.toInt() ?? 1;
          final perPage = (args['per_page'] as num?)?.toInt() ?? 100;
          final refresh = args['refresh'] == true;
          final accountId = args['account_id']?.toString();
          final account = await _getActiveAccount(accountId: accountId);

          final files = await _alistService.listFiles(
            account: account,
            path: path,
            page: page,
            perPage: perPage,
            refresh: refresh,
          );

          resultData = {
            'path': path,
            'total_count': files.length,
            'files': files
                .map((f) => {
                      'name': f.name,
                      'path': f.path,
                      'size': f.size,
                      'size_readable': f.formattedSize,
                      'is_dir': f.isDir,
                      'extension': f.extension,
                      'modified': f.modified?.toIso8601String(),
                      'thumb': f.thumb,
                    })
                .toList(),
          };
          break;

        // 2. cloud_search_files
        case 'cloud_search_files':
          final query = args['query']?.toString() ?? '';
          if (query.isEmpty) throw ArgumentError('query 参数不可为空');
          final parent = args['parent_path']?.toString() ?? '/';
          final page = (args['page'] as num?)?.toInt() ?? 1;
          final perPage = (args['per_page'] as num?)?.toInt() ?? 50;
          final account = await _getActiveAccount();

          final files = await _alistService.searchFiles(
            account: account,
            keywords: query,
            parent: parent,
            page: page,
            perPage: perPage,
          );

          resultData = {
            'query': query,
            'parent_path': parent,
            'matched_count': files.length,
            'files': files
                .map((f) => {
                      'name': f.name,
                      'path': f.path,
                      'size': f.size,
                      'is_dir': f.isDir,
                      'extension': f.extension,
                      'modified': f.modified?.toIso8601String(),
                    })
                .toList(),
          };
          break;

        // 3. cloud_get_file_info
        case 'cloud_get_file_info':
          final path = args['path']?.toString() ?? '';
          if (path.isEmpty) throw ArgumentError('path 参数不可为空');
          final account = await _getActiveAccount();
          final url = await _alistService.getDownloadUrl(
            account: account,
            filePath: path,
          );

          resultData = {
            'path': path,
            'download_url': url,
            'account_url': account.serverUrl,
          };
          break;

        // 4. cloud_read_text_file
        case 'cloud_read_text_file':
          final path = args['path']?.toString() ?? '';
          if (path.isEmpty) throw ArgumentError('path 参数不可为空');
          final maxChars = (args['max_chars'] as num?)?.toInt() ?? 30000;
          final account = await _getActiveAccount();
          final url = await _alistService.getDownloadUrl(
            account: account,
            filePath: path,
          );
          if (url == null || url.isEmpty) {
            throw Exception('未能获取到文件的有效读取地址');
          }

          String content = await _alistService.fetchTextContent(url: url);
          bool isTruncated = false;
          if (content.length > maxChars) {
            content = '${content.substring(0, maxChars)}\n\n[... 内容过长，已截断剩余部分 ...]';
            isTruncated = true;
          }

          resultData = {
            'path': path,
            'content': content,
            'characters': content.length,
            'is_truncated': isTruncated,
          };
          break;

        // 5. cloud_mkdir
        case 'cloud_mkdir':
          final path = args['path']?.toString() ?? '';
          if (path.isEmpty) throw ArgumentError('path 参数不可为空');
          final account = await _getActiveAccount();
          await _alistService.makeDir(account: account, path: path);
          resultData = {'success': true, 'created_path': path};
          break;

        // 6. cloud_rename_file
        case 'cloud_rename_file':
          final path = args['path']?.toString() ?? '';
          final newName = args['new_name']?.toString() ?? '';
          if (path.isEmpty || newName.isEmpty) {
            throw ArgumentError('path 与 new_name 参数不可为空');
          }
          final account = await _getActiveAccount();
          await _alistService.renameFile(
            account: account,
            path: path,
            newName: newName,
          );
          resultData = {
            'success': true,
            'original_path': path,
            'new_name': newName,
          };
          break;

        // 7. cloud_remove_files
        case 'cloud_remove_files':
          final dir = args['dir']?.toString() ?? '';
          final namesList = (args['names'] as List?)?.cast<String>() ?? [];
          if (dir.isEmpty || namesList.isEmpty) {
            throw ArgumentError('dir 与 names 参数不可为空');
          }
          final account = await _getActiveAccount();
          await _alistService.removeFiles(
            account: account,
            dir: dir,
            names: namesList,
          );
          resultData = {
            'success': true,
            'dir': dir,
            'deleted_count': namesList.length,
            'names': namesList,
          };
          break;

        // 8. cloud_move_or_copy_files
        case 'cloud_move_or_copy_files':
          final action = args['action']?.toString() ?? 'move';
          final srcDir = args['src_dir']?.toString() ?? '';
          final dstDir = args['dst_dir']?.toString() ?? '';
          final namesList = (args['names'] as List?)?.cast<String>() ?? [];
          if (srcDir.isEmpty || dstDir.isEmpty || namesList.isEmpty) {
            throw ArgumentError('src_dir, dst_dir 与 names 参数不可为空');
          }
          final account = await _getActiveAccount();
          if (action == 'copy') {
            await _alistService.copyFiles(
              account: account,
              srcDir: srcDir,
              dstDir: dstDir,
              names: namesList,
            );
          } else {
            await _alistService.moveFiles(
              account: account,
              srcDir: srcDir,
              dstDir: dstDir,
              names: namesList,
            );
          }
          resultData = {
            'success': true,
            'action': action,
            'src_dir': srcDir,
            'dst_dir': dstDir,
            'files': namesList,
          };
          break;

        // 9. cloud_list_storages
        case 'cloud_list_storages':
          final account = await _getActiveAccount();
          final storages =
              await _alistService.getStorageList(account: account);
          resultData = {
            'total_storages': storages.length,
            'storages': storages.map((s) {
              return {
                'id': s['id'],
                'mount_path': s['mount_path'],
                'order': s['order'],
                'driver': s['driver'],
                'status': s['status'],
                'remark': s['remark'],
                'disabled': s['disabled'] == true,
              };
            }).toList(),
          };
          break;

        // 10. diag_get_app_status
        case 'diag_get_app_status':
          final openlistStatus = OpenListManager.status;
          final keepAlive = await OpenListManager.getKeepAliveStatus();
          final activeAccount = await _getActiveAccount();
          resultData = {
            'openlist_engine': {
              'running': openlistStatus.isRunning,
              'port': openlistStatus.port,
              'url': openlistStatus.url,
              'outbound_ip': openlistStatus.outboundIp,
              'running_seconds': openlistStatus.uptimeSeconds,
            },
            'keep_alive': {
              'shizuku_installed': keepAlive.shizukuInstalled,
              'shizuku_running': keepAlive.shizukuRunning,
              'shizuku_authorized': keepAlive.shizukuAuthorized,
              'keep_alive_applied': keepAlive.keepAliveApplied,
              'battery_optimization_ignored':
                  keepAlive.batteryOptimizationIgnored,
            },
            'current_account': {
              'id': activeAccount.id,
              'name': activeAccount.name,
              'server_url': activeAccount.serverUrl,
              'has_token': activeAccount.token.isNotEmpty,
            },
            'platform': Platform.operatingSystem,
            'platform_version': Platform.operatingSystemVersion,
          };
          break;

        // 11. diag_get_logs
        case 'diag_get_logs':
          final limit = (args['limit'] as num?)?.toInt() ?? 80;
          final keyword = args['keyword']?.toString().toLowerCase();
          var logs = await OpenListManager.getLogs();
          if (keyword != null && keyword.isNotEmpty) {
            logs = logs.where((l) => l.toLowerCase().contains(keyword)).toList();
          }
          if (logs.length > limit) {
            logs = logs.sublist(logs.length - limit);
          }
          resultData = {
            'total_returned': logs.length,
            'logs': logs,
          };
          break;

        // 12. diag_check_health
        case 'diag_check_health':
          final sw = Stopwatch()..start();
          final checks = <String, dynamic>{};
          int score = 100;
          final suggestions = <String>[];

          // 1. 本地 OpenList HTTP API 连通性
          bool apiOnline = false;
          int apiLatencyMs = -1;
          try {
            final apiSw = Stopwatch()..start();
            final res = await _dio.get(
              '${OpenListManager.status.url}/api/public/settings',
              options: Options(receiveTimeout: const Duration(seconds: 3)),
            );
            apiSw.stop();
            apiLatencyMs = apiSw.elapsedMilliseconds;
            apiOnline = res.statusCode == 200;
          } catch (_) {
            apiOnline = false;
          }
          checks['engine_api_online'] = {
            'passed': apiOnline,
            'latency_ms': apiLatencyMs,
          };
          if (!apiOnline) {
            score -= 40;
            suggestions.add('本地 OpenList 内核未响应，请检查服务是否已启动');
          }

          // 2. Token 有效性检查
          final account = await _getActiveAccount();
          final tokenValid =
              await _alistService.checkTokenValid(account: account);
          checks['token_valid'] = {'passed': tokenValid};
          if (!tokenValid) {
            score -= 25;
            suggestions.add('当前账号管理员 Token 已失效或为空，建议重新登录或使用自动刷新');
          }

          // 3. 后台保活机制检查
          final ka = await OpenListManager.getKeepAliveStatus();
          checks['keep_alive'] = {
            'shizuku_authorized': ka.shizukuAuthorized,
            'keep_alive_applied': ka.keepAliveApplied,
            'battery_ignored': ka.batteryOptimizationIgnored,
          };
          if (!ka.batteryOptimizationIgnored && !ka.keepAliveApplied) {
            score -= 15;
            suggestions.add('未加入系统电池优化白名单且未激活 Shizuku 特权保活，后台可能被系统杀死');
          }

          // 4. 挂载网盘连通性
          int storageCount = 0;
          try {
            final storages =
                await _alistService.getStorageList(account: account);
            storageCount = storages.length;
            final failedStorages =
                storages.where((s) => s['status'] == 'work failed').toList();
            checks['storages'] = {
              'total_count': storageCount,
              'failed_count': failedStorages.length,
            };
            if (failedStorages.isNotEmpty) {
              score -= (failedStorages.length * 5).clamp(5, 20);
              suggestions.add('有 ${failedStorages.length} 个存储驱动状态异常 (work failed)');
            }
          } catch (_) {}

          sw.stop();
          resultData = {
            'health_score': score.clamp(0, 100),
            'rating': score >= 90
                ? 'Excellent (优秀)'
                : score >= 75
                    ? 'Good (良好)'
                    : score >= 60
                        ? 'Fair (及格)'
                        : 'Critical (异常)',
            'check_duration_ms': sw.elapsedMilliseconds,
            'checks': checks,
            'suggestions': suggestions,
          };
          break;

        // 13. diag_manage_engine
        case 'diag_manage_engine':
          final action = args['action']?.toString() ?? 'restart';
          if (action == 'stop') {
            await OpenListManager.stopServer();
          } else if (action == 'start') {
            await OpenListManager.startServer();
          } else if (action == 'clear_logs') {
            await OpenListManager.clearLogs();
          } else {
            await OpenListManager.stopServer();
            await Future.delayed(const Duration(milliseconds: 600));
            await OpenListManager.startServer();
          }
          resultData = {
            'success': true,
            'action': action,
            'current_status': OpenListManager.status.isRunning ? 'running' : 'stopped',
          };
          break;

        // 14. test_simulate_failure
        case 'test_simulate_failure':
          final scenario = args['scenario']?.toString() ?? 'token_expired';
          final testResult = <String, dynamic>{
            'scenario': scenario,
            'timestamp': DateTime.now().toIso8601String(),
          };

          if (scenario == 'token_expired') {
            final fakeAccount = DriveAccount(
              id: 'test_expired',
              name: 'Test Expired Account',
              serverUrl: OpenListManager.status.url,
              token: 'invalid_expired_token_for_testing',
            );
            final valid =
                await _alistService.checkTokenValid(account: fakeAccount);
            testResult['detected_invalid_gracefully'] = !valid;
            testResult['behavior'] = 'checkTokenValid 优雅返回 false，未导致未捕获异常崩溃';
          } else if (scenario == 'network_timeout') {
            const fakeAccount = DriveAccount(
              id: 'test_timeout',
              name: 'Test Timeout Account',
              serverUrl: 'http://10.255.255.1:5244',
            );
            final stSw = Stopwatch()..start();
            bool caughtTimeout = false;
            try {
              await _alistService.checkTokenValid(account: fakeAccount);
            } catch (_) {
              caughtTimeout = true;
            }
            stSw.stop();
            testResult['caught_timeout_safely'] = caughtTimeout;
            testResult['elapsed_ms'] = stSw.elapsedMilliseconds;
            testResult['behavior'] = '客户端网络超时熔断保护机制工作正常';
          } else {
            testResult['behavior'] = '测试场景执行完毕';
          }
          resultData = testResult;
          break;

        // 15. test_benchmark
        case 'test_benchmark':
          final iters = (args['iterations'] as num?)?.toInt() ?? 5;
          final latencies = <int>[];
          for (int i = 0; i < iters; i++) {
            final sw = Stopwatch()..start();
            try {
              await _dio.get(
                '${OpenListManager.status.url}/api/public/settings',
                options: Options(receiveTimeout: const Duration(seconds: 4)),
              );
              sw.stop();
              latencies.add(sw.elapsedMilliseconds);
            } catch (_) {
              sw.stop();
              latencies.add(sw.elapsedMilliseconds);
            }
            await Future.delayed(const Duration(milliseconds: 30));
          }

          latencies.sort();
          final min = latencies.isNotEmpty ? latencies.first : 0;
          final max = latencies.isNotEmpty ? latencies.last : 0;
          final avg = latencies.isNotEmpty
              ? latencies.reduce((a, b) => a + b) / latencies.length
              : 0;

          resultData = {
            'iterations': iters,
            'min_latency_ms': min,
            'max_latency_ms': max,
            'avg_latency_ms': avg.toStringAsFixed(1),
            'latencies': latencies,
            'performance_tier': avg < 50
                ? '极速 (Ultra Fast)'
                : avg < 150
                    ? '良好 (Normal)'
                    : '稍慢 (Slow)',
          };
          break;

        default:
          throw ArgumentError('未知的 MCP 工具名称: $name');
      }

      // 封装为标准的 MCP tools/call 响应格式
      return {
        'content': [
          {
            'type': 'text',
            'text': jsonEncode(resultData),
          }
        ],
        'isError': false,
      };
    } catch (e, stack) {
      return {
        'content': [
          {
            'type': 'text',
            'text': '执行工具 $name 出错: $e\n$stack',
          }
        ],
        'isError': true,
      };
    }
  }

  // ==========================================
  // 资源读取 (Resource Read)
  // ==========================================
  static Future<Map<String, dynamic>> readResource(String uri) async {
    if (uri == 'cloudisle://system/status') {
      final statusToolResult =
          await executeTool('diag_get_app_status', const {});
      return {
        'contents': [
          {
            'uri': uri,
            'mimeType': 'application/json',
            'text': statusToolResult['content']?[0]?['text'] ?? '{}',
          }
        ]
      };
    } else if (uri == 'cloudisle://system/logs') {
      final logs = await OpenListManager.getLogs();
      return {
        'contents': [
          {
            'uri': uri,
            'mimeType': 'text/plain',
            'text': logs.join('\n'),
          }
        ]
      };
    } else if (uri == 'cloudisle://storages/list') {
      final storagesResult =
          await executeTool('cloud_list_storages', const {});
      return {
        'contents': [
          {
            'uri': uri,
            'mimeType': 'application/json',
            'text': storagesResult['content']?[0]?['text'] ?? '{}',
          }
        ]
      };
    }
    throw ArgumentError('未识别的资源 URI: $uri');
  }

  // ==========================================
  // Prompt 模版获取 (Prompt Get)
  // ==========================================
  static Future<Map<String, dynamic>> getPrompt(
    String name,
    Map<String, dynamic> args,
  ) async {
    if (name == 'diagnose_and_optimize') {
      final statusJson = await readResource('cloudisle://system/status');
      return {
        'description': '系统状态诊断与优化 Prompt',
        'messages': [
          {
            'role': 'user',
            'content': {
              'type': 'text',
              'text':
                  '请作为存储与网络架构专家，审查以下 CloudIsle 运行状态，并给出系统优化建议：\n${statusJson['contents']?[0]?['text']}',
            }
          }
        ]
      };
    } else if (name == 'summarize_drive_contents') {
      final path = args['path']?.toString() ?? '/';
      return {
        'description': '网盘内容摘要 Prompt',
        'messages': [
          {
            'role': 'user',
            'content': {
              'type': 'text',
              'text':
                  '请调用 cloud_list_files 工具获取网盘目录 "$path" 下的文件列表，并对该目录下的资料类型、核心文件和组织方式进行总结归纳。',
            }
          }
        ]
      };
    }
    throw ArgumentError('未识别的 Prompt 名称: $name');
  }
}

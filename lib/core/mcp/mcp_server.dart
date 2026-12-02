import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'mcp_protocol.dart';
import 'mcp_tool_registry.dart';

/// MCP 服务端运行状态快照
class McpServerStatus {
  final bool isRunning;
  final int port;
  final String localUrl;
  final String lanUrl;
  final int activeSessions;
  final int totalRequests;
  final DateTime? startedAt;

  const McpServerStatus({
    this.isRunning = false,
    this.port = 5245,
    this.localUrl = 'http://127.0.0.1:5245',
    this.lanUrl = '',
    this.activeSessions = 0,
    this.totalRequests = 0,
    this.startedAt,
  });

  String get uptimeString {
    if (startedAt == null) return '00:00:00';
    final diff = DateTime.now().difference(startedAt!);
    final h = diff.inHours.toString().padLeft(2, '0');
    final m = (diff.inMinutes % 60).toString().padLeft(2, '0');
    final s = (diff.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }
}

/// 核心 MCP (Model Context Protocol) 传输与调度服务器
class McpServer {
  static final McpServer instance = McpServer._internal();
  McpServer._internal();

  HttpServer? _server;
  int _port = 5245;
  bool _allowLan = true;
  bool _requireAuth = false;
  String _authToken = '';

  int _totalRequests = 0;
  DateTime? _startedAt;

  // 活跃 SSE 会话映射表: sessionId -> HttpResponse
  final Map<String, HttpResponse> _activeSseSessions = {};

  // 实时活动日志广播流（供前端 UI 监视）
  final StreamController<String> _activityLogController =
      StreamController<String>.broadcast();
  Stream<String> get activityLogStream => _activityLogController.stream;
  final List<String> _recentLogs = [];
  List<String> get recentLogs => List.unmodifiable(_recentLogs);

  // 状态广播流
  final StreamController<McpServerStatus> _statusController =
      StreamController<McpServerStatus>.broadcast();
  Stream<McpServerStatus> get statusStream => _statusController.stream;

  McpServerStatus _status = const McpServerStatus();
  McpServerStatus get status => _status;

  void _log(String message) {
    final now = DateTime.now();
    final timeStr =
        "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}";
    final entry = '[$timeStr] $message';
    _recentLogs.add(entry);
    if (_recentLogs.length > 120) {
      _recentLogs.removeAt(0);
    }
    _activityLogController.add(entry);
    debugPrint('[MCP] $message');
  }

  void _updateStatus() {
    _status = McpServerStatus(
      isRunning: _server != null,
      port: _port,
      localUrl: 'http://127.0.0.1:$_port',
      lanUrl: _status.lanUrl,
      activeSessions: _activeSseSessions.length,
      totalRequests: _totalRequests,
      startedAt: _startedAt,
    );
    _statusController.add(_status);
  }

  /// 启动 MCP 服务器
  Future<bool> start({
    int port = 5245,
    bool allowLan = true,
    bool requireAuth = false,
    String authToken = '',
    String outboundIp = '',
  }) async {
    if (_server != null) {
      await stop();
    }

    _port = port;
    _allowLan = allowLan;
    _requireAuth = requireAuth;
    _authToken = authToken;

    try {
      final bindAddress =
          _allowLan ? InternetAddress.anyIPv4 : InternetAddress.loopbackIPv4;
      _server = await HttpServer.bind(bindAddress, _port, shared: true);
      _startedAt = DateTime.now();

      final lan = outboundIp.isNotEmpty
          ? 'http://$outboundIp:$_port'
          : 'http://127.0.0.1:$_port';
      _status = McpServerStatus(
        isRunning: true,
        port: _port,
        localUrl: 'http://127.0.0.1:$_port',
        lanUrl: lan,
        activeSessions: 0,
        totalRequests: 0,
        startedAt: _startedAt,
      );
      _statusController.add(_status);

      _log('🚀 MCP 服务已启动，监听端口: $_port (局域网共享: $_allowLan)');
      _log('📍 本机 SSE 入口: http://127.0.0.1:$_port/sse');
      if (outboundIp.isNotEmpty && outboundIp != '127.0.0.1') {
        _log('🌐 局域网 SSE 入口: http://$outboundIp:$_port/sse');
      }

      _server!.listen(
        _handleRequest,
        onError: (e) {
          _log('❌ HTTP 监听异常: $e');
        },
      );

      return true;
    } catch (e) {
      _log('❌ 启动 MCP 服务失败: $e');
      _server = null;
      _updateStatus();
      return false;
    }
  }

  /// 停止 MCP 服务
  Future<void> stop() async {
    if (_server == null) return;
    try {
      for (final res in _activeSseSessions.values) {
        try {
          res.close();
        } catch (_) {}
      }
      _activeSseSessions.clear();
      await _server?.close(force: true);
      _server = null;
      _startedAt = null;
      _log('🛑 MCP 服务已停止');
    } catch (e) {
      _log('停止服务时发生异常: $e');
    } finally {
      _updateStatus();
    }
  }

  /// 请求路由分发与处理
  Future<void> _handleRequest(HttpRequest request) async {
    final response = request.response;
    _applyCorsHeaders(response);

    // OPTIONS 预检请求快速返回
    if (request.method == 'OPTIONS') {
      response.statusCode = HttpStatus.noContent;
      await response.close();
      return;
    }

    final path = request.uri.path;

    // 1. 探针 / 健康检查: /health 或 /ping
    if (path == '/health' || path == '/ping') {
      response.statusCode = HttpStatus.ok;
      response.headers.contentType = ContentType.json;
      response.write(jsonEncode({
        'status': 'ok',
        'server': 'CloudIsle-MCP',
        'version': '1.1.1',
        'protocol_version': '2024-11-05',
        'active_sessions': _activeSseSessions.length,
        'uptime_seconds': _startedAt != null
            ? DateTime.now().difference(_startedAt!).inSeconds
            : 0,
      }));
      await response.close();
      return;
    }

    // 2. 鉴权校验（仅当开启 requireAuth 且非 loopback 时严格拦截）
    if (_requireAuth && _authToken.isNotEmpty) {
      final authHeader = request.headers.value(HttpHeaders.authorizationHeader);
      final queryToken = request.uri.queryParameters['token'];
      final bearer = authHeader?.replaceFirst(RegExp(r'^Bearer\s+', caseSensitive: false), '');
      final isTokenMatch = (bearer == _authToken) || (queryToken == _authToken);

      final isLoopback = request.connectionInfo?.remoteAddress.isLoopback == true;
      if (!isTokenMatch && !isLoopback) {
        _log('⚠️ 收到未授权访问请求: ${request.uri}');
        response.statusCode = HttpStatus.unauthorized;
        response.headers.contentType = ContentType.json;
        response.write(jsonEncode({
          'error': 'Unauthorized: Bearer token is invalid or missing',
        }));
        await response.close();
        return;
      }
    }

    // 3. SSE 长连接握手端点: GET /sse
    if (request.method == 'GET' && path == '/sse') {
      await _handleSseConnect(request);
      return;
    }

    // 4. SSE 消息推送接收端点: POST /message
    if (request.method == 'POST' && path == '/message') {
      await _handleSseMessage(request);
      return;
    }

    // 5. 无状态通用 JSON-RPC 端点: POST /mcp 或 POST /jsonrpc
    if (request.method == 'POST' && (path == '/mcp' || path == '/jsonrpc' || path == '/')) {
      await _handleDirectJsonRpc(request);
      return;
    }

    // 默认 404
    response.statusCode = HttpStatus.notFound;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode({'error': 'Not Found', 'path': path}));
    await response.close();
  }

  /// 处理 SSE 握手
  Future<void> _handleSseConnect(HttpRequest request) async {
    final response = request.response;
    final sessionId = _generateSessionId();

    response.statusCode = HttpStatus.ok;
    response.headers.set(HttpHeaders.contentTypeHeader, 'text/event-stream; charset=utf-8');
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-cache, no-transform');
    response.headers.set(HttpHeaders.connectionHeader, 'keep-alive');
    response.headers.set('X-Accel-Buffering', 'no');

    _activeSseSessions[sessionId] = response;
    _updateStatus();
    _log('🔌 [SSE] 新客户端建立长连接 (Session ID: $sessionId)');

    // 发送标准 MCP endpoint 事件告知客户端消息上报地址
    final endpointData = '/message?sessionId=$sessionId';
    response.write('event: endpoint\r\ndata: $endpointData\r\n\r\n');
    await response.flush();

    // 监听客户端连接断开
    unawaited(request.response.done.then((_) {
      _activeSseSessions.remove(sessionId);
      _updateStatus();
      _log('🔌 [SSE] 客户端已断开长连接 (Session ID: $sessionId)');
    }).catchError((_) {
      _activeSseSessions.remove(sessionId);
      _updateStatus();
    }));
  }

  /// 处理来自 /message 的 JSON-RPC 请求并把响应通过 SSE 流推回
  Future<void> _handleSseMessage(HttpRequest request) async {
    final sessionId = request.uri.queryParameters['sessionId'];
    final sseResponse = sessionId != null ? _activeSseSessions[sessionId] : null;

    final bodyStr = await utf8.decodeStream(request);
    _totalRequests++;
    _updateStatus();

    try {
      final json = jsonDecode(bodyStr);
      if (json is Map<String, dynamic>) {
        final mcpReq = McpRequest.fromJson(json);
        _log('📥 [RPC] 收到方法调用: ${mcpReq.method} (ID: ${mcpReq.id})');

        final mcpResp = await _dispatchMcpMethod(mcpReq);
        final respJsonStr = mcpResp.toJsonString();

        // 1. 推送到 SSE 流
        if (sseResponse != null) {
          sseResponse.write('event: message\r\ndata: $respJsonStr\r\n\r\n');
          await sseResponse.flush();
        }

        // 2. 同时回复 HTTP POST (双工保险机制)
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.json;
        request.response.write(respJsonStr);
        await request.response.close();
      } else {
        throw const FormatException('请求体必须是标准的 JSON 对象');
      }
    } catch (e) {
      _log('❌ [RPC] 处理请求出错: $e');
      request.response.statusCode = HttpStatus.badRequest;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'jsonrpc': '2.0',
        'id': null,
        'error': {'code': McpError.parseError, 'message': e.toString()}
      }));
      await request.response.close();
    }
  }

  /// 处理直接通过 POST /mcp 无状态发送的 JSON-RPC 请求
  Future<void> _handleDirectJsonRpc(HttpRequest request) async {
    final bodyStr = await utf8.decodeStream(request);
    _totalRequests++;
    _updateStatus();

    try {
      final json = jsonDecode(bodyStr);
      if (json is Map<String, dynamic>) {
        final mcpReq = McpRequest.fromJson(json);
        _log('📥 [Direct-RPC] 调用: ${mcpReq.method} (ID: ${mcpReq.id})');
        final mcpResp = await _dispatchMcpMethod(mcpReq);

        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.json;
        request.response.write(mcpResp.toJsonString());
        await request.response.close();
      } else {
        throw const FormatException('请求体必须是标准的 JSON 对象');
      }
    } catch (e) {
      request.response.statusCode = HttpStatus.badRequest;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'jsonrpc': '2.0',
        'id': null,
        'error': {'code': McpError.parseError, 'message': e.toString()}
      }));
      await request.response.close();
    }
  }

  /// 调度执行具体的 MCP 方法
  Future<McpResponse> _dispatchMcpMethod(McpRequest req) async {
    final method = req.method;
    final params = req.params;

    switch (method) {
      // 1. MCP 握手协商
      case 'initialize':
        return McpResponse.success(
          id: req.id,
          result: {
            'protocolVersion': '2024-11-05',
            'serverInfo': {
              'name': 'CloudIsle-MCP',
              'version': '1.1.1',
            },
            'capabilities': {
              'tools': {'listChanged': false},
              'resources': {'subscribe': false, 'listChanged': false},
              'prompts': {'listChanged': false},
            },
          },
        );

      case 'notifications/initialized':
        return McpResponse.success(id: req.id, result: {});

      case 'ping':
        return McpResponse.success(id: req.id, result: {});

      // 2. 工具列表
      case 'tools/list':
        final tools = McpToolRegistry.getAllTools();
        return McpResponse.success(
          id: req.id,
          result: {'tools': tools.map((t) => t.toJson()).toList()},
        );

      // 3. 执行工具
      case 'tools/call':
        final toolName = params['name']?.toString() ?? '';
        final arguments = (params['arguments'] is Map)
            ? Map<String, dynamic>.from(params['arguments'] as Map)
            : <String, dynamic>{};

        _log('⚙️ 执行工具: $toolName');
        final sw = Stopwatch()..start();
        final callResult = await McpToolRegistry.executeTool(toolName, arguments);
        sw.stop();
        _log('✅ 工具 $toolName 执行完毕 (${sw.elapsedMilliseconds}ms)');

        return McpResponse.success(id: req.id, result: callResult);

      // 4. 资源列表与读取
      case 'resources/list':
        final resources = McpToolRegistry.getAllResources();
        return McpResponse.success(
          id: req.id,
          result: {'resources': resources.map((r) => r.toJson()).toList()},
        );

      case 'resources/read':
        final uri = params['uri']?.toString() ?? '';
        try {
          final resData = await McpToolRegistry.readResource(uri);
          return McpResponse.success(id: req.id, result: resData);
        } catch (e) {
          return McpResponse.error(
            id: req.id,
            code: McpError.invalidParams,
            message: e.toString(),
          );
        }

      // 5. Prompt 列表与获取
      case 'prompts/list':
        final prompts = McpToolRegistry.getAllPrompts();
        return McpResponse.success(
          id: req.id,
          result: {'prompts': prompts.map((p) => p.toJson()).toList()},
        );

      case 'prompts/get':
        final promptName = params['name']?.toString() ?? '';
        final arguments = (params['arguments'] is Map)
            ? Map<String, dynamic>.from(params['arguments'] as Map)
            : <String, dynamic>{};
        try {
          final pData = await McpToolRegistry.getPrompt(promptName, arguments);
          return McpResponse.success(id: req.id, result: pData);
        } catch (e) {
          return McpResponse.error(
            id: req.id,
            code: McpError.invalidParams,
            message: e.toString(),
          );
        }

      default:
        return McpResponse.error(
          id: req.id,
          code: McpError.methodNotFound,
          message: '未知的 MCP 方法: $method',
        );
    }
  }

  void _applyCorsHeaders(HttpResponse res) {
    res.headers.set('Access-Control-Allow-Origin', '*');
    res.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS, PUT, DELETE');
    res.headers.set('Access-Control-Allow-Headers', 'Content-Type, Authorization, X-Requested-With');
    res.headers.set('Access-Control-Max-Age', '86400');
  }

  String _generateSessionId() {
    final rand = Random.secure();
    final bytes = List<int>.generate(8, (_) => rand.nextInt(256));
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${DateTime.now().millisecondsSinceEpoch}_$hex';
  }
}


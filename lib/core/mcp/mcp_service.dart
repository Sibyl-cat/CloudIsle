import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/openlist_manager.dart';
import 'mcp_server.dart';

/// MCP 服务持久化配置模型
class McpConfig {
  final bool enabled;
  final int port;
  final bool allowLan;
  final bool requireAuth;
  final String authToken;

  const McpConfig({
    this.enabled = false,
    this.port = 5245,
    this.allowLan = true,
    this.requireAuth = true,
    this.authToken = '',
  });

  McpConfig copyWith({
    bool? enabled,
    int? port,
    bool? allowLan,
    bool? requireAuth,
    String? authToken,
  }) {
    return McpConfig(
      enabled: enabled ?? this.enabled,
      port: port ?? this.port,
      allowLan: allowLan ?? this.allowLan,
      requireAuth: requireAuth ?? this.requireAuth,
      authToken: authToken ?? this.authToken,
    );
  }
}

/// MCP 状态与管理 Notifier
class McpNotifier extends StateNotifier<McpServerStatus> {
  McpNotifier() : super(const McpServerStatus()) {
    _init();
  }

  static const _prefEnabledKey = 'mcp_server_enabled_v1';
  static const _prefPortKey = 'mcp_server_port_v1';
  static const _prefLanKey = 'mcp_server_allow_lan_v1';
  static const _prefAuthKey = 'mcp_server_require_auth_v1';
  static const _prefTokenKey = 'mcp_server_auth_token_v1';

  McpConfig _config = const McpConfig();
  McpConfig get config => _config;

  final McpServer _server = McpServer.instance;

  Future<void> _init() async {
    // 监听底层状态流
    _server.statusStream.listen((newStatus) {
      state = newStatus;
    });

    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(_prefEnabledKey) ?? false;
    final port = prefs.getInt(_prefPortKey) ?? 5245;
    final allowLan = prefs.getBool(_prefLanKey) ?? true;
    final requireAuth = prefs.getBool(_prefAuthKey) ?? true;
    var token = prefs.getString(_prefTokenKey) ?? '';

    if (token.isEmpty) {
      token = _generateSecureToken();
      await prefs.setString(_prefTokenKey, token);
    }

    _config = McpConfig(
      enabled: enabled,
      port: port,
      allowLan: allowLan,
      requireAuth: requireAuth,
      authToken: token,
    );

    if (enabled) {
      await startServer();
    }
  }

  /// 启动 MCP 服务器
  Future<bool> startServer() async {
    final ip = OpenListManager.status.outboundIp;
    final ok = await _server.start(
      port: _config.port,
      allowLan: _config.allowLan,
      requireAuth: _config.requireAuth,
      authToken: _config.authToken,
      outboundIp: ip,
    );
    state = _server.status;
    return ok;
  }

  /// 停止 MCP 服务器
  Future<void> stopServer() async {
    await _server.stop();
    state = _server.status;
  }

  /// 重启 MCP 服务器
  Future<bool> restartServer() async {
    await stopServer();
    return await startServer();
  }

  /// 切换启用/禁用状态
  Future<void> toggleEnabled(bool enabled) async {
    _config = _config.copyWith(enabled: enabled);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefEnabledKey, enabled);

    if (enabled) {
      await startServer();
    } else {
      await stopServer();
    }
  }

  /// 更新端口号
  Future<void> setPort(int port) async {
    if (port < 1024 || port > 65535) return;
    _config = _config.copyWith(port: port);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_prefPortKey, port);
    if (_config.enabled) {
      await restartServer();
    }
  }

  /// 切换局域网访问权限
  Future<void> toggleAllowLan(bool allow) async {
    _config = _config.copyWith(allowLan: allow);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefLanKey, allow);
    if (_config.enabled) {
      await restartServer();
    }
  }

  /// 切换是否需要鉴权 Token
  Future<void> toggleRequireAuth(bool require) async {
    _config = _config.copyWith(requireAuth: require);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefAuthKey, require);
    if (_config.enabled) {
      await restartServer();
    }
  }

  /// 重新生成安全 Token
  Future<String> regenerateToken() async {
    final newToken = _generateSecureToken();
    _config = _config.copyWith(authToken: newToken);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefTokenKey, newToken);
    if (_config.enabled && _config.requireAuth) {
      await restartServer();
    }
    return newToken;
  }

  static String _generateSecureToken() {
    final rand = Random.secure();
    final bytes = List<int>.generate(16, (_) => rand.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}

/// Riverpod 全局 Provider
final mcpProvider =
    StateNotifierProvider<McpNotifier, McpServerStatus>((ref) {
  return McpNotifier();
});


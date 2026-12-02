import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

class DecodedTextResult {
  final String text;
  final String charset;

  const DecodedTextResult({
    required this.text,
    required this.charset,
  });
}

class PickedUploadFile {
  final String path;
  final String name;
  final int size;

  const PickedUploadFile({
    required this.path,
    required this.name,
    required this.size,
  });
}

class KeepAliveStatus {
  final bool shizukuInstalled;
  final bool shizukuRunning;
  final bool shizukuAuthorized;
  final bool keepAliveApplied;
  final bool batteryOptimizationIgnored;

  const KeepAliveStatus({
    this.shizukuInstalled = false,
    this.shizukuRunning = false,
    this.shizukuAuthorized = false,
    this.keepAliveApplied = false,
    this.batteryOptimizationIgnored = false,
  });

  factory KeepAliveStatus.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null) return const KeepAliveStatus();
    return KeepAliveStatus(
      shizukuInstalled: map['shizukuInstalled'] == true,
      shizukuRunning: map['shizukuRunning'] == true,
      shizukuAuthorized: map['shizukuAuthorized'] == true,
      keepAliveApplied: map['keepAliveApplied'] == true,
      batteryOptimizationIgnored: map['batteryOptimizationIgnored'] == true,
    );
  }
}

class OpenListStatus {
  final bool isRunning;
  final String url;
  final int port;
  final String outboundIp;
  final DateTime? startedAt;

  const OpenListStatus({
    required this.isRunning,
    this.url = 'http://127.0.0.1:5244',
    this.port = 5244,
    this.outboundIp = '127.0.0.1',
    this.startedAt,
  });

  int get uptimeSeconds =>
      startedAt != null ? DateTime.now().difference(startedAt!).inSeconds : 0;
}

class OpenListManager {
  static const MethodChannel _channel = MethodChannel('com.cloudisle.drive/openlist');
  static final Dio _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 3),
    receiveTimeout: const Duration(seconds: 3),
  ));

  static const String _adminPwdKey = 'openlist_admin_password';
  static const String _autoShizukuKey = 'openlist_auto_shizuku_keepalive';
  static String _cachedAdminPwd = 'admin';

  static OpenListStatus _status = const OpenListStatus(isRunning: false);
  static OpenListStatus get status => _status;

  static final StreamController<OpenListStatus> _statusController = StreamController<OpenListStatus>.broadcast();
  static Stream<OpenListStatus> get statusStream => _statusController.stream;

  /// 获取当前配置的管理员密码（默认为 admin）
  static Future<String> getAdminPassword() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_adminPwdKey);
      if (saved != null && saved.isNotEmpty) {
        _cachedAdminPwd = saved;
      }
    } catch (_) {}
    return _cachedAdminPwd;
  }

  static Future<OpenListStatus>? _startingFuture;

  /// 启动本地内置 OpenList 服务
  /// 应用启动时 main() 与 DriveNotifier 都会调用，这里合并并发调用，避免原生层重复拉起两个服务实例
  static Future<OpenListStatus> startServer({String? dataDir}) {
    final inFlight = _startingFuture;
    if (inFlight != null) return inFlight;
    final future = _startServerInternal(dataDir: dataDir);
    _startingFuture = future;
    future.whenComplete(() => _startingFuture = null).ignore();
    return future;
  }

  static Future<OpenListStatus> _startServerInternal({String? dataDir}) async {
    try {
      final currentPwd = await getAdminPassword();
      final res = await _channel.invokeMethod<Map>('startOpenList', {
        if (dataDir != null) 'dataDir': dataDir,
        'adminPassword': currentPwd,
      });

      final url = res?['url'] as String? ?? 'http://127.0.0.1:5244';
      final port = (res?['port'] as num?)?.toInt() ?? 5244;
      final ip = res?['outboundIp'] as String? ?? '127.0.0.1';

      // 验证服务端口及 API 路由连通性
      bool running = false;
      for (int i = 0; i < 12; i++) {
        running = await pingServer(url);
        if (running) break;
        await Future.delayed(const Duration(milliseconds: 500));
      }

      _status = OpenListStatus(
        isRunning: running,
        url: url,
        port: port,
        outboundIp: ip,
        startedAt: running ? (_status.startedAt ?? DateTime.now()) : null,
      );
      _statusController.add(_status);

      // 如果用户已开启自动 Shizuku 保活，服务启动后自动尝试静默注入特权保活
      if (running) {
        _tryAutoApplyShizukuKeepAlive();
      }
      return _status;
    } catch (e) {
      _status = const OpenListStatus(isRunning: false);
      _statusController.add(_status);
      rethrow;
    }
  }

  static Future<void> _tryAutoApplyShizukuKeepAlive() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final autoEnable = prefs.getBool(_autoShizukuKey) ?? true;
      if (!autoEnable) return;
      final st = await getKeepAliveStatus();
      if (st.shizukuRunning && st.shizukuAuthorized && !st.keepAliveApplied) {
        await applyShizukuKeepAlive(silent: true);
      }
    } catch (_) {}
  }

  /// 检查服务及公开 API 路由是否已就绪
  static Future<bool> pingServer(String baseUrl) async {
    try {
      final res = await _dio.get('$baseUrl/api/public/settings');
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// 停止本地服务
  static Future<void> stopServer() async {
    try {
      await _channel.invokeMethod('stopOpenList');
      _status = const OpenListStatus(isRunning: false);
      _statusController.add(_status);
    } catch (_) {}
  }

  /// 设置管理员初始密码并保存
  static Future<bool> setAdminPassword(String password) async {
    try {
      final res = await _channel.invokeMethod<bool>('setAdminPassword', {
        'password': password,
      });
      if (res == true) {
        _cachedAdminPwd = password;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_adminPwdKey, password);
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 获取 OpenList 原生内核运行日志
  static Future<List<String>> getLogs() async {
    try {
      final res = await _channel.invokeMethod<List>('getLogs');
      if (res != null) {
        return res.map((e) => e.toString()).toList();
      }
      return [];
    } catch (e) {
      return ['[Flutter] 获取系统日志失败: $e'];
    }
  }

  /// 清空 OpenList 原生日志缓冲区
  static Future<bool> clearLogs() async {
    try {
      final res = await _channel.invokeMethod<bool>('clearLogs');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  /// 检查内核是否在运行
  static Future<bool> isRunning() async {
    try {
      final running = await _channel.invokeMethod<bool>('isRunning') ?? false;
      if (running != _status.isRunning) {
        _status = OpenListStatus(
          isRunning: running,
          url: _status.url,
          port: _status.port,
          outboundIp: _status.outboundIp,
          startedAt: running ? (_status.startedAt ?? DateTime.now()) : null,
        );
        _statusController.add(_status);
      }
      return running;
    } catch (_) {
      return false;
    }
  }

  /// 调用原生系统文件选择器，选取要上传到网盘的手机本地文件
  static Future<PickedUploadFile?> pickFileForUpload() async {
    try {
      final res = await _channel.invokeMethod<Map>('pickFile');
      if (res == null) return null;
      final path = res['path']?.toString() ?? '';
      final name = res['name']?.toString() ?? '';
      final size = (res['size'] as num?)?.toInt() ?? 0;
      if (path.isEmpty) return null;
      return PickedUploadFile(
        path: path,
        name: name.isNotEmpty ? name : 'upload_file',
        size: size,
      );
    } catch (_) {
      return null;
    }
  }

  /// 唤起外部播放器直接串流播放直链（支持 VLC / MX Player / MPV / 系统选择器）
  static Future<bool> openWithExternalPlayer({
    required String url,
    String mimeType = 'video/*',
    String title = '媒体播放',
    String? packageName,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>('openWithExternalPlayer', {
        'url': url,
        'mimeType': mimeType,
        'title': title,
        if (packageName != null && packageName.isNotEmpty) 'packageName': packageName,
      });
      if (ok == true) return true;
    } catch (_) {}

    try {
      final uri = Uri.parse(url);
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  /// 检查是否已授予 Android 11+ 所有文件访问权限 (用于挂载本机存储目录)
  static Future<bool> checkAllFilesAccess() async {
    try {
      return await _channel.invokeMethod<bool>('checkAllFilesAccess') ?? true;
    } catch (_) {
      return true;
    }
  }

  /// 引导跳转开启 Android 11+ 所有文件访问权限
  static Future<bool> requestAllFilesAccess() async {
    try {
      return await _channel.invokeMethod<bool>('requestAllFilesAccess') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 获取当前 Shizuku 与系统电池优化保活状态
  static Future<KeepAliveStatus> getKeepAliveStatus() async {
    try {
      final res = await _channel.invokeMethod<Map>('getKeepAliveStatus');
      return KeepAliveStatus.fromMap(res);
    } catch (_) {
      return const KeepAliveStatus();
    }
  }

  /// 一键激活 Shizuku / Root 特权级保活
  static Future<Map<String, dynamic>> applyShizukuKeepAlive({bool silent = false}) async {
    try {
      final res = await _channel.invokeMethod<Map>('applyShizukuKeepAlive', {
        'silent': silent,
      });
      if (res != null) {
        return Map<String, dynamic>.from(res);
      }
    } catch (e) {
      return {'success': false, 'message': '调用失败: $e'};
    }
    return {'success': false, 'message': '未知错误'};
  }

  /// 请求加入系统原生「忽略电池优化」白名单
  static Future<bool> requestIgnoreBatteryOptimizations() async {
    try {
      return await _channel.invokeMethod<bool>('requestIgnoreBatteryOptimizations') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 打开手机上的 Shizuku 管理器 App
  static Future<bool> openShizukuApp() async {
    try {
      return await _channel.invokeMethod<bool>('openShizukuApp') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 调用原生 ICU 字符集引擎对文本字节流进行智能编码检测与解码（解决 GBK/GB18030/UTF-16/Big5 乱码）
  static Future<DecodedTextResult> decodeTextBytes(
    Uint8List bytes, {
    String charset = 'auto',
  }) async {
    if (bytes.isEmpty) {
      return const DecodedTextResult(text: '', charset: 'UTF-8');
    }
    try {
      final res = await _channel.invokeMethod<Map>('decodeTextBytes', {
        'bytes': bytes,
        'charset': charset,
      });
      if (res != null) {
        return DecodedTextResult(
          text: res['text']?.toString() ?? '',
          charset: res['charset']?.toString() ?? 'UTF-8',
        );
      }
    } catch (_) {}

    // 兜底纯 Dart 解码
    try {
      final text = utf8.decode(bytes, allowMalformed: false);
      return DecodedTextResult(text: text, charset: 'UTF-8');
    } catch (_) {
      return DecodedTextResult(
        text: utf8.decode(bytes, allowMalformed: true),
        charset: 'UTF-8',
      );
    }
  }
}

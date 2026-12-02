import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/openlist_manager.dart';
import 'download_task.dart';

class DownloadManager extends ChangeNotifier {
  static final DownloadManager instance = DownloadManager._internal();

  DownloadManager._internal();

  static const int maxConcurrentDownloads = 3;
  static const String _storageKeyV2 = 'cloudisle_download_tasks_v2';
  static const String _legacyStorageKey = 'hubdrive_download_tasks_v2';

  final Dio _dio = Dio();
  final List<DownloadTask> _tasks = [];
  bool _isInitialized = false;
  bool _isScheduling = false;

  List<DownloadTask> get tasks => List.unmodifiable(_tasks);
  List<DownloadTask> get activeTasks =>
      _tasks.where((t) => t.status != DownloadStatus.completed).toList();
  List<DownloadTask> get completedTasks =>
      _tasks.where((t) => t.status == DownloadStatus.completed).toList();

  int get _downloadingCount =>
      _tasks.where((t) => t.status == DownloadStatus.downloading).length;

  Future<void> initialize() async {
    if (_isInitialized) return;
    _isInitialized = true;
    await _loadAllTasks();
  }

  /// 获取系统可用的下载目录
  Future<String> getDownloadDirectory() async {
    if (Platform.isAndroid) {
      // 1. 优先尝试公共 Download/CloudIsle 目录
      try {
        final publicDir = Directory('/storage/emulated/0/Download');
        if (await publicDir.exists()) {
          final isleDir = Directory('${publicDir.path}/CloudIsle');
          if (!await isleDir.exists()) {
            await isleDir.create(recursive: true);
          }
          return isleDir.path;
        }
      } catch (_) {}

      // 2. 尝试系统标准应用专属外部 Download 目录（无需额外权限）
      try {
        final extDirs = await getExternalStorageDirectories(
          type: StorageDirectory.downloads,
        );
        if (extDirs != null && extDirs.isNotEmpty) {
          final dir = extDirs.first;
          if (!await dir.exists()) {
            await dir.create(recursive: true);
          }
          return dir.path;
        }
      } catch (_) {}
    }

    // 3. 应用内部文档目录安全兜底
    final docDir = await getApplicationDocumentsDirectory();
    final downloadDir = Directory('${docDir.path}/downloads');
    if (!await downloadDir.exists()) {
      await downloadDir.create(recursive: true);
    }
    return downloadDir.path;
  }

  /// 请求存储权限（增强超时保护，防止系统弹窗挂起卡死）
  Future<bool> checkAndRequestPermissions() async {
    if (!Platform.isAndroid) return true;
    try {
      final hasAllAccess = await OpenListManager.checkAllFilesAccess();
      if (hasAllAccess) return true;

      final status = await Permission.storage.status.timeout(
        const Duration(milliseconds: 1500),
        onTimeout: () => PermissionStatus.granted,
      );
      if (status.isDenied) {
        final result = await Permission.storage.request().timeout(
          const Duration(seconds: 4),
          onTimeout: () => PermissionStatus.denied,
        );
        return result.isGranted || result.isLimited;
      }
    } catch (_) {}
    return true;
  }

  /// 启动新下载任务（支持并发队列控制）
  Future<DownloadTask> enqueue({
    required String url,
    required String filename,
    Map<String, dynamic>? headers,
  }) async {
    await initialize();
    await checkAndRequestPermissions();

    final dirPath = await getDownloadDirectory();
    String safeFilename = _sanitizeFilename(filename);
    if (safeFilename.isEmpty) {
      safeFilename = 'download_${DateTime.now().millisecondsSinceEpoch}';
    }
    String targetPath = '$dirPath/$safeFilename';

    // 避免重名覆盖
    int counter = 1;
    final file = File(targetPath);
    if (await file.exists()) {
      final dotIndex = safeFilename.lastIndexOf('.');
      final nameWithoutExt =
          dotIndex != -1 ? safeFilename.substring(0, dotIndex) : safeFilename;
      final ext = dotIndex != -1 ? safeFilename.substring(dotIndex) : '';
      while (await File('$dirPath/${nameWithoutExt}_$counter$ext').exists()) {
        counter++;
      }
      safeFilename = '${nameWithoutExt}_$counter$ext';
      targetPath = '$dirPath/$safeFilename';
    }

    final task = DownloadTask(
      id: '${DateTime.now().millisecondsSinceEpoch}_${_tasks.length}',
      url: url,
      filename: safeFilename,
      savePath: targetPath,
      status: DownloadStatus.pending,
      speed: '排队中...',
      headers: headers,
    );

    _tasks.insert(0, task);
    await _saveAllTasks();
    notifyListeners();

    _scheduleNextTasks();
    return task;
  }

  /// 调度排队中的任务，确保不超过最大并发数（消除死循环与 UI 线程阻塞）
  void _scheduleNextTasks() {
    if (_isScheduling) return;
    _isScheduling = true;

    try {
      while (_downloadingCount < maxConcurrentDownloads) {
        final nextPending = _tasks
            .where((t) => t.status == DownloadStatus.pending)
            .toList();
        if (nextPending.isEmpty) break;

        final task = nextPending.last; // 先进先出调度
        // 关键修复：必须在同步上下文立即标记为 downloading 并创建 CancelToken，消除重入死循环与异步暂停竞态
        task.cancelToken = CancelToken();
        task.status = DownloadStatus.downloading;
        task.speed = '连接中...';

        unawaited(_startOrResumeTask(task));
      }
    } finally {
      _isScheduling = false;
    }
  }

  /// 核心下载与 206 安全断点续传实现
  Future<void> _startOrResumeTask(DownloadTask task) async {
    final token = task.cancelToken ?? CancelToken();
    task.cancelToken = token;

    final file = File(task.savePath);
    int startBytes = 0;
    try {
      if (!await file.parent.exists()) {
        await file.parent.create(recursive: true);
      }
      if (await file.exists()) {
        startBytes = await file.length();
      }
    } catch (_) {
      startBytes = 0;
    }

    // 如果在检查本地文件期间任务已被暂停或移除，立即中止，避免覆盖用户状态
    if (task.status != DownloadStatus.downloading ||
        token.isCancelled ||
        !_tasks.any((t) => t.id == task.id)) {
      _scheduleNextTasks();
      return;
    }

    // 若本地残留大小已达到或超过已知总大小，从 0 重新写入，避免触发 HTTP 416 Range Not Satisfiable
    if (task.totalBytes > 0 && startBytes >= task.totalBytes) {
      startBytes = 0;
    }

    task.errorMessage = null;
    task.speed = '连接中...';
    task.receivedBytes = startBytes;
    notifyListeners();

    int lastReceived = startBytes;
    DateTime lastTime = DateTime.now();

    final reqHeaders = <String, dynamic>{
      'User-Agent':
          'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
    };
    if (task.headers != null) {
      reqHeaders.addAll(task.headers!);
    }
    if (startBytes > 0) {
      reqHeaders['Range'] = 'bytes=$startBytes-';
    }

    try {
      final response = await _dio.get<ResponseBody>(
        task.url,
        options: Options(
          headers: reqHeaders,
          responseType: ResponseType.stream,
          followRedirects: true,
          sendTimeout: const Duration(seconds: 15),
          receiveTimeout: const Duration(seconds: 30),
          validateStatus: (status) => status != null && status < 400,
        ),
        cancelToken: token,
      );

      final statusCode = response.statusCode ?? 200;
      final isPartialContent = statusCode == 206 && startBytes > 0;

      // 如果服务端不支持 Range 而返回 200 OK，必须从 0 覆盖写入，防止文件追加损坏
      if (!isPartialContent) {
        startBytes = 0;
        lastReceived = 0;
        task.receivedBytes = 0;
      }

      final totalHeader = response.headers.value('content-length');
      final contentLength = totalHeader != null ? int.tryParse(totalHeader) : null;
      if (contentLength != null && contentLength > 0) {
        task.totalBytes = isPartialContent ? (startBytes + contentLength) : contentLength;
      }

      final raf = await file.open(
        mode: isPartialContent ? FileMode.append : FileMode.write,
      );
      int currentReceived = startBytes;
      bool rafClosed = false;

      try {
        await for (final chunk in response.data!.stream) {
          if (task.status != DownloadStatus.downloading ||
              token.isCancelled ||
              (task.cancelToken?.isCancelled ?? false) ||
              !_tasks.any((t) => t.id == task.id)) {
            await raf.close();
            rafClosed = true;
            if (_tasks.any((t) => t.id == task.id)) {
              task.status = DownloadStatus.paused;
              task.speed = '已暂停';
              await _saveAllTasks();
              notifyListeners();
            }
            _scheduleNextTasks();
            return;
          }

          await raf.writeFrom(chunk);
          currentReceived += chunk.length;
          task.receivedBytes = currentReceived;

          if (task.totalBytes > 0) {
            task.progress = (currentReceived / task.totalBytes).clamp(0.0, 1.0);
          }

          final now = DateTime.now();
          final elapsed = now.difference(lastTime).inMilliseconds;
          if (elapsed >= 600) {
            final bytesPerSec = ((currentReceived - lastReceived) * 1000) / elapsed;
            task.speed = '${DownloadTask.formatBytes(bytesPerSec.toInt())}/s';
            lastReceived = currentReceived;
            lastTime = now;
            notifyListeners();
          }
        }
      } finally {
        if (!rafClosed) {
          try {
            await raf.close();
          } catch (_) {}
        }
      }

      if (!_tasks.any((t) => t.id == task.id) ||
          task.status != DownloadStatus.downloading ||
          token.isCancelled ||
          (task.cancelToken?.isCancelled ?? false)) {
        return;
      }

      task.status = DownloadStatus.completed;
      task.progress = 1.0;
      if (task.totalBytes <= 0) {
        task.totalBytes = currentReceived;
      }
      task.speed = '已完成';
      await _saveAllTasks();
      notifyListeners();
    } on DioException catch (e) {
      if (!_tasks.any((t) => t.id == task.id)) {
        return;
      }
      if (CancelToken.isCancel(e) || task.status == DownloadStatus.paused) {
        task.status = DownloadStatus.paused;
        task.speed = '已暂停';
      } else {
        task.status = DownloadStatus.failed;
        task.errorMessage = e.message ?? '下载异常中断';
        task.speed = '失败';
      }
      await _saveAllTasks();
      notifyListeners();
    } catch (e) {
      if (!_tasks.any((t) => t.id == task.id)) {
        return;
      }
      if (task.status == DownloadStatus.paused || token.isCancelled) {
        task.status = DownloadStatus.paused;
        task.speed = '已暂停';
      } else {
        task.status = DownloadStatus.failed;
        task.errorMessage = e.toString();
        task.speed = '失败';
      }
      await _saveAllTasks();
      notifyListeners();
    } finally {
      _scheduleNextTasks();
    }
  }

  /// 暂停任务
  void pauseTask(String taskId) {
    final task = _findTask(taskId);
    if (task == null) return;
    if (task.status == DownloadStatus.downloading) {
      task.status = DownloadStatus.paused;
      task.speed = '已暂停';
      task.cancelToken?.cancel('User paused download');
      _saveAllTasks();
      notifyListeners();
      _scheduleNextTasks();
    } else if (task.status == DownloadStatus.pending) {
      task.status = DownloadStatus.paused;
      task.speed = '已暂停';
      _saveAllTasks();
      notifyListeners();
    }
  }

  /// 全部暂停
  void pauseAll() {
    for (final task in activeTasks) {
      if (task.status == DownloadStatus.downloading ||
          task.status == DownloadStatus.pending) {
        task.status = DownloadStatus.paused;
        task.speed = '已暂停';
        task.cancelToken?.cancel('User paused all');
      }
    }
    _saveAllTasks();
    notifyListeners();
  }

  /// 全部开始/重试
  void resumeAll() {
    for (final task in activeTasks) {
      if (task.status == DownloadStatus.paused ||
          task.status == DownloadStatus.failed) {
        task.status = DownloadStatus.pending;
        task.speed = '排队中...';
      }
    }
    _saveAllTasks();
    notifyListeners();
    _scheduleNextTasks();
  }

  /// 清空已完成任务记录
  Future<void> clearCompleted() async {
    _tasks.removeWhere((t) => t.status == DownloadStatus.completed);
    await _saveAllTasks();
    notifyListeners();
  }

  /// 继续任务（断点续传），支持 paused 与 failed 两种状态（采用异步排队调度，避免阻塞 UI）
  Future<void> resumeTask(String taskId) async {
    final task = _findTask(taskId);
    if (task == null ||
        (task.status != DownloadStatus.paused &&
            task.status != DownloadStatus.failed)) {
      return;
    }

    task.status = DownloadStatus.pending;
    task.speed = '排队中...';
    await _saveAllTasks();
    notifyListeners();

    _scheduleNextTasks();
  }

  /// 取消/删除任务
  Future<void> removeTask(String taskId, {bool deleteFile = true}) async {
    final task = _findTask(taskId);
    if (task == null) return;

    if (task.status == DownloadStatus.downloading) {
      task.cancelToken?.cancel('User deleted task');
    }

    _tasks.removeWhere((t) => t.id == taskId);
    await _saveAllTasks();
    notifyListeners();

    if (deleteFile) {
      // 延时等待可能正在进行的文件 I/O 关闭释放句柄
      await Future.delayed(const Duration(milliseconds: 150));
      try {
        final f = File(task.savePath);
        if (await f.exists()) {
          await f.delete();
        }
      } catch (e) {
        debugPrint('Delete file error: $e');
      }
    }

    _scheduleNextTasks();
  }

  /// 打开已下载文件
  Future<OpenResult> openFile(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      return OpenResult(
        type: ResultType.fileNotFound,
        message: '文件不存在或已被移动',
      );
    }
    return await OpenFilex.open(filePath);
  }

  DownloadTask? _findTask(String id) {
    try {
      return _tasks.firstWhere((t) => t.id == id);
    } catch (_) {
      return null;
    }
  }

  String _sanitizeFilename(String name) {
    return name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
  }

  Future<void> _saveAllTasks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = _tasks.map((t) => t.toJson()).toList();
      await prefs.setString(_storageKeyV2, jsonEncode(list));
    } catch (e) {
      debugPrint('Save downloads failed: $e');
    }
  }

  Future<void> _loadAllTasks() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      String? str = prefs.getString(_storageKeyV2);
      str ??= prefs.getString(_legacyStorageKey);
      if (str == null) return;

      final List data = jsonDecode(str);
      for (final item in data) {
        if (item is! Map) continue;
        final task = DownloadTask.fromJson(Map<String, dynamic>.from(item));
        final file = File(task.savePath);
        if (task.status == DownloadStatus.completed) {
          if (await file.exists()) {
            _tasks.add(task);
          }
        } else {
          // 如果此前是在下载中被异常退出或中断，重置为 paused，防止占满并发坑位导致新任务假死
          if (task.status == DownloadStatus.downloading) {
            task.status = DownloadStatus.paused;
            task.speed = '已暂停';
          }
          // 未完成的任务：同步磁盘上实际已写入的字节数以支持精准续传
          if (await file.exists()) {
            final actualLen = await file.length();
            task.receivedBytes = actualLen;
            if (task.totalBytes > 0) {
              task.progress = (actualLen / task.totalBytes).clamp(0.0, 1.0);
            }
          } else {
            task.receivedBytes = 0;
            task.progress = 0.0;
          }
          _tasks.add(task);
        }
      }
      notifyListeners();
    } catch (e) {
      debugPrint('Load downloads failed: $e');
    }
  }
}


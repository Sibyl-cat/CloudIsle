import 'package:dio/dio.dart';

enum DownloadStatus {
  pending,
  downloading,
  paused,
  completed,
  failed,
  cancelled,
}

class DownloadTask {
  final String id;
  final String url;
  final String filename;
  String savePath;
  DownloadStatus status;
  double progress;
  int receivedBytes;
  int totalBytes;
  String speed;
  String? errorMessage;
  final DateTime createdAt;
  final Map<String, dynamic>? headers;
  CancelToken? cancelToken;

  DownloadTask({
    required this.id,
    required this.url,
    required this.filename,
    required this.savePath,
    this.status = DownloadStatus.pending,
    this.progress = 0.0,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.speed = '等待中',
    this.errorMessage,
    DateTime? createdAt,
    this.headers,
    this.cancelToken,
  }) : createdAt = createdAt ?? DateTime.now();

  String get formattedReceivedSize => formatBytes(receivedBytes);
  String get formattedTotalSize => formatBytes(totalBytes);

  String get progressSummary {
    if (totalBytes > 0) {
      return '$formattedReceivedSize / $formattedTotalSize';
    }
    return formattedReceivedSize;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'url': url,
        'filename': filename,
        'savePath': savePath,
        'status': status.index,
        'progress': progress,
        'receivedBytes': receivedBytes,
        'totalBytes': totalBytes,
        'errorMessage': errorMessage,
        'createdAt': createdAt.toIso8601String(),
        if (headers != null) 'headers': headers,
      };

  factory DownloadTask.fromJson(Map<String, dynamic> json) {
    final rawStatus = (json['status'] as num?)?.toInt() ?? 0;
    DownloadStatus restoredStatus = DownloadStatus.values[
        rawStatus.clamp(0, DownloadStatus.values.length - 1)];

    // 冷启动恢复时，正在下载或排队中的任务转为已暂停，方便用户断点续传
    if (restoredStatus == DownloadStatus.downloading ||
        restoredStatus == DownloadStatus.pending) {
      restoredStatus = DownloadStatus.paused;
    }

    final received = (json['receivedBytes'] as num?)?.toInt() ?? 0;
    final total = (json['totalBytes'] as num?)?.toInt() ?? 0;
    final prog = total > 0
        ? (received / total).clamp(0.0, 1.0)
        : ((json['progress'] as num?)?.toDouble() ?? 0.0);

    return DownloadTask(
      id: json['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
      url: json['url']?.toString() ?? '',
      filename: json['filename']?.toString() ?? 'unknown',
      savePath: json['savePath']?.toString() ?? '',
      status: restoredStatus,
      progress: restoredStatus == DownloadStatus.completed ? 1.0 : prog,
      receivedBytes: received,
      totalBytes: total,
      speed: restoredStatus == DownloadStatus.completed
          ? '已完成'
          : (restoredStatus == DownloadStatus.failed ? '失败' : '已暂停'),
      errorMessage: json['errorMessage']?.toString(),
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
      headers: json['headers'] is Map
          ? Map<String, dynamic>.from(json['headers'] as Map)
          : null,
    );
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}

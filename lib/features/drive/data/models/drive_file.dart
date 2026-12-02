import 'package:flutter/material.dart';

enum DriveFileCategory {
  all,
  video,
  image,
  audio,
  document,
  archive,
}

class DriveFile {
  final String name;
  final String path;
  final int size;
  final bool isDir;
  final DateTime? modified;
  final String? thumb;
  final String? rawUrl;

  const DriveFile({
    required this.name,
    required this.path,
    required this.size,
    required this.isDir,
    this.modified,
    this.thumb,
    this.rawUrl,
  });

  String get formattedSize {
    if (isDir) return '文件夹';
    if (size <= 0) return '0 B';
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    if (size < 1024 * 1024 * 1024) {
      return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(size / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String get formattedDate {
    if (modified == null) return '';
    return '${modified!.year}-${modified!.month.toString().padLeft(2, '0')}-${modified!.day.toString().padLeft(2, '0')} '
        '${modified!.hour.toString().padLeft(2, '0')}:${modified!.minute.toString().padLeft(2, '0')}';
  }

  String get extension {
    final dotIndex = name.lastIndexOf('.');
    if (dotIndex != -1 && dotIndex < name.length - 1) {
      return name.substring(dotIndex + 1).toLowerCase();
    }
    return '';
  }

  bool get isVideo => const {
        'mp4',
        'mkv',
        'avi',
        'mov',
        'wmv',
        'flv',
        'webm',
        'm4v',
        'ts',
        'rmvb',
        'm3u8',
      }.contains(extension);

  bool get isAudio => const {
        'mp3',
        'flac',
        'wav',
        'aac',
        'ogg',
        'm4a',
        'opus',
        'wma',
        'ape',
      }.contains(extension);

  bool get isImage => const {
        'jpg',
        'jpeg',
        'png',
        'gif',
        'webp',
        'bmp',
        'heic',
      }.contains(extension);

  bool get isTextPreviewable => const {
        'txt',
        'md',
        'markdown',
        'json',
        'yaml',
        'yml',
        'xml',
        'html',
        'htm',
        'css',
        'js',
        'ts',
        'dart',
        'py',
        'java',
        'kt',
        'c',
        'cpp',
        'h',
        'go',
        'rs',
        'sh',
        'bat',
        'ini',
        'conf',
        'log',
        'csv',
        'sql',
        'srt',
        'ass',
        'vtt',
        'lrc',
      }.contains(extension);

  bool get isDocument =>
      isTextPreviewable ||
      const {'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'rtf', 'epub'}
          .contains(extension);

  bool get isArchive => const {
        'zip',
        'rar',
        '7z',
        'tar',
        'gz',
        'bz2',
        'xz',
        'iso',
        'apk',
      }.contains(extension);

  String get mimeType {
    if (isVideo) {
      switch (extension) {
        case 'mkv':
          return 'video/x-matroska';
        case 'webm':
          return 'video/webm';
        case 'avi':
          return 'video/x-msvideo';
        case 'mov':
          return 'video/quicktime';
        default:
          return 'video/mp4';
      }
    }
    if (isAudio) {
      switch (extension) {
        case 'flac':
          return 'audio/flac';
        case 'wav':
          return 'audio/wav';
        case 'ogg':
          return 'audio/ogg';
        case 'm4a':
          return 'audio/mp4';
        default:
          return 'audio/mpeg';
      }
    }
    if (isImage) {
      return 'image/$extension';
    }
    return '*/*';
  }

  bool matchesCategory(DriveFileCategory category) {
    if (category == DriveFileCategory.all) return true;
    if (isDir) return true; // 文件夹在分类浏览时仍保留以便进入子目录
    switch (category) {
      case DriveFileCategory.all:
        return true;
      case DriveFileCategory.video:
        return isVideo;
      case DriveFileCategory.image:
        return isImage;
      case DriveFileCategory.audio:
        return isAudio;
      case DriveFileCategory.document:
        return isDocument;
      case DriveFileCategory.archive:
        return isArchive;
    }
  }

  IconData get icon {
    if (isDir) return Icons.folder_rounded;
    if (isVideo) return Icons.video_file_rounded;
    if (isAudio) return Icons.audio_file_rounded;
    if (isImage) return Icons.image_rounded;
    if (extension == 'apk') return Icons.android_rounded;
    if (isArchive) return Icons.archive_rounded;
    if (extension == 'pdf') return Icons.picture_as_pdf_rounded;
    if (const {'xls', 'xlsx', 'csv'}.contains(extension)) {
      return Icons.table_chart_rounded;
    }
    if (const {'ppt', 'pptx'}.contains(extension)) {
      return Icons.slideshow_rounded;
    }
    if (const {'dart', 'json', 'html', 'js', 'py', 'java', 'kt', 'go', 'cpp', 'sh', 'yaml', 'xml'}
        .contains(extension)) {
      return Icons.code_rounded;
    }
    if (isDocument) return Icons.description_rounded;
    return Icons.insert_drive_file_rounded;
  }

  Color get iconColor {
    if (isDir) return Colors.amber.shade700;
    if (isVideo) return Colors.deepOrange;
    if (isAudio) return Colors.teal;
    if (isImage) return Colors.purpleAccent;
    if (extension == 'apk') return Colors.lightGreen.shade700;
    if (isArchive) return Colors.indigo;
    if (extension == 'pdf') return Colors.redAccent;
    if (const {'xls', 'xlsx', 'csv'}.contains(extension)) return Colors.green;
    if (isDocument) return Colors.blue;
    return Colors.blueGrey;
  }

  factory DriveFile.fromAlistJson(Map<String, dynamic> json, String parentPath) {
    final name = json['name'] as String? ?? '未命名';
    final isDir = json['is_dir'] as bool? ?? false;
    final size = (json['size'] as num?)?.toInt() ?? 0;
    final rawUrl = json['raw_url'] as String?;
    final thumb = json['thumb'] as String?;

    DateTime? mod;
    final modifiedStr = json['modified'] as String?;
    if (modifiedStr != null) {
      mod = DateTime.tryParse(modifiedStr);
    }

    final cleanParent = parentPath.endsWith('/') ? parentPath : '$parentPath/';
    final fullPath = parentPath == '/' ? '/$name' : '$cleanParent$name';

    return DriveFile(
      name: name,
      path: fullPath,
      size: size,
      isDir: isDir,
      modified: mod,
      thumb: thumb,
      rawUrl: rawUrl,
    );
  }
}

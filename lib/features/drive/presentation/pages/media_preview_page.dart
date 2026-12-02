import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../../../core/download/download_manager.dart';
import '../../../../core/services/openlist_manager.dart';
import '../../../navigation/presentation/providers/navigation_provider.dart';
import '../../data/models/drive_file.dart';
import '../providers/drive_provider.dart';

/// 1. 全屏图片画廊预览器（支持目录内左右滑动切换、双指缩放、直链下载）
class ImageGalleryPreviewPage extends ConsumerStatefulWidget {
  final List<DriveFile> imageFiles;
  final int initialIndex;

  const ImageGalleryPreviewPage({
    super.key,
    required this.imageFiles,
    this.initialIndex = 0,
  });

  @override
  ConsumerState<ImageGalleryPreviewPage> createState() =>
      _ImageGalleryPreviewPageState();
}

class _ImageGalleryPreviewPageState
    extends ConsumerState<ImageGalleryPreviewPage> {
  late PageController _pageController;
  late int _currentIndex;
  final Map<String, String> _resolvedUrls = {};

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _pageController = PageController(initialPage: widget.initialIndex);
    _resolveUrlForIndex(_currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _resolveUrlForIndex(int index) async {
    if (index < 0 || index >= widget.imageFiles.length) return;
    final file = widget.imageFiles[index];
    if (_resolvedUrls.containsKey(file.path)) return;

    if (file.rawUrl != null && file.rawUrl!.isNotEmpty) {
      if (mounted) {
        setState(() => _resolvedUrls[file.path] = file.rawUrl!);
      }
      return;
    }

    final url = await ref.read(driveProvider.notifier).getDownloadUrl(file);
    if (url != null && url.isNotEmpty && mounted) {
      setState(() => _resolvedUrls[file.path] = url);
    }
  }

  Future<void> _downloadCurrentImage() async {
    final file = widget.imageFiles[_currentIndex];
    final url = _resolvedUrls[file.path] ??
        await ref.read(driveProvider.notifier).getDownloadUrl(file);
    if (url == null || url.isEmpty) return;

    await DownloadManager.instance.enqueue(
      url: url,
      filename: file.name,
      headers: ref.read(driveProvider.notifier).downloadHeadersFor(url),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已加入下载队列: ${file.name}'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentFile = widget.imageFiles[_currentIndex];
    final currentUrl = _resolvedUrls[currentFile.path] ?? currentFile.thumb;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black87,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              currentFile.name,
              style: const TextStyle(fontSize: 15, color: Colors.white),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '${_currentIndex + 1} / ${widget.imageFiles.length}  •  ${currentFile.formattedSize}',
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
          ],
        ),
        actions: [
          if (currentUrl != null && currentUrl.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.link_rounded, color: Colors.white),
              tooltip: '复制图片直链',
              onPressed: () {
                Clipboard.setData(ClipboardData(text: currentUrl));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('已复制图片直链到剪贴板'),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              },
            ),
          IconButton(
            icon: const Icon(Icons.download_rounded, color: Colors.white),
            tooltip: '保存原图到手机',
            onPressed: _downloadCurrentImage,
          ),
        ],
      ),
      body: PageView.builder(
        controller: _pageController,
        itemCount: widget.imageFiles.length,
        onPageChanged: (idx) {
          setState(() => _currentIndex = idx);
          _resolveUrlForIndex(idx);
          if (idx + 1 < widget.imageFiles.length) {
            _resolveUrlForIndex(idx + 1);
          }
        },
        itemBuilder: (context, index) {
          final file = widget.imageFiles[index];
          final imageUrl = _resolvedUrls[file.path] ?? file.thumb;

          if (imageUrl == null || imageUrl.isEmpty) {
            return const Center(
              child: CircularProgressIndicator(color: Colors.white70),
            );
          }

          return InteractiveViewer(
            minScale: 0.8,
            maxScale: 4.5,
            child: Center(
              child: Image.network(
                imageUrl,
                fit: BoxFit.contain,
                loadingBuilder: (context, child, loadingProgress) {
                  if (loadingProgress == null) return child;
                  return Center(
                    child: CircularProgressIndicator(
                      value: loadingProgress.expectedTotalBytes != null
                          ? loadingProgress.cumulativeBytesLoaded /
                              loadingProgress.expectedTotalBytes!
                          : null,
                      color: Colors.white70,
                    ),
                  );
                },
                errorBuilder: (context, error, stackTrace) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.broken_image_rounded,
                        size: 64,
                        color: Colors.white54,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '图片加载失败 (${file.name})',
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ],
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 2. 音视频流媒体在线播放与外部播放器唤起中心
class MediaStreamPlayerPage extends ConsumerStatefulWidget {
  final DriveFile file;

  const MediaStreamPlayerPage({super.key, required this.file});

  @override
  ConsumerState<MediaStreamPlayerPage> createState() =>
      _MediaStreamPlayerPageState();
}

class _MediaStreamPlayerPageState extends ConsumerState<MediaStreamPlayerPage> {
  String? _streamUrl;
  bool _isLoading = true;
  String? _errorMsg;
  WebViewController? _webController;
  double _playbackRate = 1.0;

  @override
  void initState() {
    super.initState();
    _initStream();
  }

  @override
  void dispose() {
    try {
      _webController?.runJavaScript(
        "var m = document.getElementById('media'); if(m) { m.pause(); m.src = ''; }",
      );
      _webController?.loadHtmlString('about:blank');
    } catch (_) {}
    super.dispose();
  }

  Future<void> _initStream() async {
    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    final url = await ref.read(driveProvider.notifier).getDownloadUrl(widget.file);
    if (!mounted) return;

    if (url == null || url.isEmpty) {
      setState(() {
        _isLoading = false;
        _errorMsg = '无法获取该媒体文件的流媒体直链，请检查网盘连接或授权状态';
      });
      return;
    }

    _streamUrl = url;
    final html = _buildHtmlPlayer(
      streamUrl: url,
      title: widget.file.name,
      isAudio: widget.file.isAudio,
    );

    final controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0F0F0F))
      ..loadHtmlString(html);

    setState(() {
      _webController = controller;
      _isLoading = false;
    });
  }

  String _buildHtmlPlayer({
    required String streamUrl,
    required String title,
    required bool isAudio,
  }) {
    final safeUrl = const HtmlEscape().convert(streamUrl);
    final safeTitle = const HtmlEscape().convert(title);

    if (isAudio) {
      return '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<style>
  body {
    margin: 0; padding: 24px;
    background: linear-gradient(145deg, #121824, #090c12);
    color: #fff; font-family: sans-serif;
    display: flex; flex-direction: column;
    align-items: center; justify-content: center;
    height: calc(100vh - 48px); text-align: center;
  }
  .disc {
    width: 110px; height: 110px; border-radius: 50%;
    background: radial-gradient(circle, #1b6ef3 22%, #1e293b 68%);
    display: flex; align-items: center; justify-content: center;
    box-shadow: 0 8px 30px rgba(27,110,243,0.35);
    margin-bottom: 18px;
  }
  .title { font-size: 15px; font-weight: 600; margin-bottom: 18px; word-break: break-all; }
  audio { width: 100%; max-width: 420px; }
</style>
</head>
<body>
  <div class="disc">
    <svg width="42" height="42" viewBox="0 0 24 24" fill="white">
      <path d="M12 3v10.55c-.59-.34-1.27-.55-2-.55-2.21 0-4 1.79-4 4s1.79 4 4 4 4-1.79 4-4V7h4V3h-6z"/>
    </svg>
  </div>
  <div class="title">$safeTitle</div>
  <audio id="media" controls autoplay preload="auto" src="$safeUrl"></audio>
</body>
</html>
''';
    }

    return '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
<style>
  html, body {
    margin: 0; padding: 0; width: 100%; height: 100%;
    background-color: #000; overflow: hidden;
    display: flex; align-items: center; justify-content: center;
  }
  video {
    width: 100%; height: 100%; max-height: 100vh;
    object-fit: contain; background: #000;
  }
</style>
</head>
<body>
  <video id="media" controls autoplay playsinline preload="metadata" src="$safeUrl"></video>
</body>
</html>
''';
  }

  Future<void> _setSpeed(double speed) async {
    setState(() => _playbackRate = speed);
    try {
      await _webController?.runJavaScript(
        "var m = document.getElementById('media'); if(m) { m.playbackRate = $speed; }",
      );
    } catch (_) {}
  }

  Future<void> _launchExternal({String? packageName, required String label}) async {
    final url = _streamUrl;
    if (url == null || url.isEmpty) return;

    // 唤起外部播放器前先暂停内置 WebView 媒体，防止内外部播放器双重声音叠加
    try {
      await _webController?.runJavaScript(
        "var m = document.getElementById('media'); if(m) { m.pause(); }",
      );
    } catch (_) {}

    final ok = await OpenListManager.openWithExternalPlayer(
      url: url,
      mimeType: widget.file.mimeType,
      title: widget.file.name,
      packageName: packageName,
    );
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('未能唤起 $label，请确认手机已安装对应播放器'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final speeds = [0.75, 1.0, 1.25, 1.5, 2.0, 3.0];

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.file.name,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        actions: [
          if (_streamUrl != null)
            IconButton(
              icon: const Icon(Icons.open_in_new_rounded),
              tooltip: '用系统外部播放器打开',
              onPressed: () => _launchExternal(label: '外部播放器'),
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMsg != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.error_outline_rounded,
                            size: 56, color: colorScheme.error),
                        const SizedBox(height: 12),
                        Text(_errorMsg!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _initStream,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('重试解析直链'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 24),
                  children: [
                    // 1. 播放器主视窗
                    AspectRatio(
                      aspectRatio: 16 / 9,
                      child: Container(
                        color: Colors.black,
                        child: _webController != null
                            ? WebViewWidget(controller: _webController!)
                            : const SizedBox.shrink(),
                      ),
                    ),

                    // 2. 倍速控制条
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            const Icon(Icons.speed_rounded, size: 18),
                            const SizedBox(width: 6),
                            const Text(
                              '倍速:',
                              style: TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(width: 8),
                            for (final s in speeds)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ChoiceChip(
                                  label: Text('${s}x'),
                                  selected: _playbackRate == s,
                                  visualDensity: VisualDensity.compact,
                                  onSelected: (_) => _setSpeed(s),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),

                    // 3. 文件信息与操作卡片
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Card(
                        color: colorScheme.surfaceContainer,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.file.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '大小: ${widget.file.formattedSize}  •  格式: ${widget.file.extension.toUpperCase()}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const Divider(height: 24),
                              Row(
                                children: [
                                  Icon(Icons.play_circle_fill_rounded,
                                      size: 20, color: colorScheme.primary),
                                  const SizedBox(width: 8),
                                  const Expanded(
                                    child: Text(
                                      '使用外部专业播放器串流播放（支持 MKV / HEVC / ASS 字幕 / 蓝光原盘）',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton.icon(
                                    onPressed: () =>
                                        _launchExternal(label: '系统播放器'),
                                    icon: const Icon(
                                        Icons.open_in_new_rounded,
                                        size: 18),
                                    label: const Text('选择外部播放器'),
                                  ),
                                  FilledButton.tonalIcon(
                                    onPressed: () => _launchExternal(
                                      packageName: 'org.videolan.vlc',
                                      label: 'VLC',
                                    ),
                                    icon: const Icon(
                                        Icons.ondemand_video_rounded,
                                        size: 18),
                                    label: const Text('VLC 播放'),
                                  ),
                                  FilledButton.tonalIcon(
                                    onPressed: () => _launchExternal(
                                      packageName: 'com.mxtech.videoplayer.ad',
                                      label: 'MX Player',
                                    ),
                                    icon: const Icon(
                                        Icons.smart_display_rounded,
                                        size: 18),
                                    label: const Text('MX Player'),
                                  ),
                                  FilledButton.tonalIcon(
                                    onPressed: () => _launchExternal(
                                      packageName: 'is.xyz.mpv',
                                      label: 'MPV',
                                    ),
                                    icon: const Icon(Icons.movie_rounded,
                                        size: 18),
                                    label: const Text('MPV 播放器'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: () {
                                        if (_streamUrl != null) {
                                          Clipboard.setData(
                                            ClipboardData(text: _streamUrl!),
                                          );
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            const SnackBar(
                                              content: Text('已复制流媒体直链到剪贴板'),
                                              behavior:
                                                  SnackBarBehavior.floating,
                                            ),
                                          );
                                        }
                                      },
                                      icon: const Icon(Icons.link_rounded,
                                          size: 18),
                                      label: const Text('复制串流直链'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: () async {
                                        if (_streamUrl == null) return;
                                        await DownloadManager.instance.enqueue(
                                          url: _streamUrl!,
                                          filename: widget.file.name,
                                          headers: ref
                                              .read(driveProvider.notifier)
                                              .downloadHeadersFor(_streamUrl!),
                                        );
                                        if (context.mounted) {
                                          ScaffoldMessenger.of(context)
                                              .showSnackBar(
                                            SnackBar(
                                              content: Text(
                                                  '已加入缓存下载: ${widget.file.name}'),
                                              behavior:
                                                  SnackBarBehavior.floating,
                                              action: SnackBarAction(
                                                label: '查看传输',
                                                onPressed: () {
                                                  Navigator.pop(context);
                                                  ref
                                                      .read(
                                                          navigationIndexProvider
                                                              .notifier)
                                                      .state = 1;
                                                },
                                              ),
                                            ),
                                          );
                                        }
                                      },
                                      icon: const Icon(Icons.download_rounded,
                                          size: 18),
                                      label: const Text('缓存到手机'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }
}

/// 3. 文本 / 代码 / Markdown / 字幕在线阅读器
class TextPreviewPage extends ConsumerStatefulWidget {
  final DriveFile file;

  const TextPreviewPage({super.key, required this.file});

  @override
  ConsumerState<TextPreviewPage> createState() => _TextPreviewPageState();
}

class _TextPreviewPageState extends ConsumerState<TextPreviewPage> {
  Uint8List? _rawBytes;
  String _content = '';
  String _selectedCharset = 'auto';
  String _detectedCharset = 'UTF-8';
  bool _isLoading = true;
  String? _errorMsg;
  bool _softWrap = true;
  double _fontSize = 14.0;

  static const List<Map<String, String>> _charsetOptions = [
    {'value': 'auto', 'label': '自动识别编码 (Auto)'},
    {'value': 'GB18030', 'label': 'GBK / GB18030 (简体中文)'},
    {'value': 'UTF-8', 'label': 'UTF-8 (通用万国码)'},
    {'value': 'BIG5', 'label': 'Big5 (繁体中文)'},
    {'value': 'UTF-16LE', 'label': 'UTF-16LE (Unicode)'},
    {'value': 'UTF-16BE', 'label': 'UTF-16BE (Unicode)'},
    {'value': 'SHIFT_JIS', 'label': 'Shift_JIS (日文编码)'},
  ];

  @override
  void initState() {
    super.initState();
    _loadContent();
  }

  Future<void> _loadContent() async {
    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    try {
      final notifier = ref.read(driveProvider.notifier);
      final url = await notifier.getDownloadUrl(widget.file);
      if (url == null || url.isEmpty) {
        throw Exception('无法获取文件直链');
      }
      final bytes = await notifier.service.fetchTextBytes(
        url: url,
        fileSize: widget.file.size,
      );
      _rawBytes = bytes;
      await _applyCharsetDecode(_selectedCharset);
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMsg = '加载文档内容失败: $e';
        });
      }
    }
  }

  Future<void> _applyCharsetDecode(String charset) async {
    final bytes = _rawBytes;
    if (bytes == null) return;
    final res = await OpenListManager.decodeTextBytes(
      bytes,
      charset: charset,
    );
    if (mounted) {
      setState(() {
        _selectedCharset = charset;
        _detectedCharset = res.charset;
        _content = res.text;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.file.name,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            Text(
              '${widget.file.formattedSize}  •  编码: $_detectedCharset',
              style: TextStyle(
                fontSize: 11,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: '切换文本字符编码',
            icon: const Icon(Icons.translate_rounded),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            onSelected: (charset) => _applyCharsetDecode(charset),
            itemBuilder: (ctx) => _charsetOptions.map((opt) {
              final val = opt['value']!;
              final isSelected = _selectedCharset == val;
              return PopupMenuItem<String>(
                value: val,
                child: Row(
                  children: [
                    Icon(
                      isSelected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      size: 18,
                      color: isSelected
                          ? colorScheme.primary
                          : colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        opt['label']!,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight:
                              isSelected ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
          IconButton(
            icon: Icon(_softWrap
                ? Icons.wrap_text_rounded
                : Icons.notes_rounded),
            tooltip: _softWrap ? '关闭自动换行' : '开启自动换行',
            onPressed: () => setState(() => _softWrap = !_softWrap),
          ),
          IconButton(
            icon: const Icon(Icons.text_increase_rounded),
            tooltip: '调整字号',
            onPressed: () {
              setState(() {
                _fontSize = _fontSize >= 22.0 ? 12.5 : _fontSize + 1.5;
              });
            },
          ),
          IconButton(
            icon: const Icon(Icons.copy_all_rounded),
            tooltip: '复制全文',
            onPressed: () {
              if (_content.isEmpty) return;
              Clipboard.setData(ClipboardData(text: _content));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('已复制全部文本内容到剪贴板'),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMsg != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.error_outline_rounded,
                            size: 48, color: colorScheme.error),
                        const SizedBox(height: 12),
                        Text(_errorMsg!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _loadContent,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                )
              : Scrollbar(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    scrollDirection: Axis.vertical,
                    child: _softWrap
                        ? SelectableText(
                            _content,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: _fontSize,
                              height: 1.45,
                            ),
                          )
                        : SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SelectableText(
                              _content,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: _fontSize,
                                height: 1.45,
                              ),
                            ),
                          ),
                  ),
                ),
    );
  }
}


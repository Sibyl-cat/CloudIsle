import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/download/download_manager.dart';
import '../../../../core/download/download_provider.dart';
import '../../../../core/download/download_task.dart';

class TransferPage extends ConsumerStatefulWidget {
  const TransferPage({super.key});

  @override
  ConsumerState<TransferPage> createState() => _TransferPageState();
}

class _TransferPageState extends ConsumerState<TransferPage> {
  int _selectedTab = 0; // 0: 进行中, 1: 已完成

  Future<void> _showNewUrlDownloadDialog(BuildContext context) async {
    final urlController = TextEditingController();
    final nameController = TextEditingController();

    // 尝试自动读取剪贴板中的 http/https 链接
    try {
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      final text = clip?.text?.trim() ?? '';
      if (text.startsWith('http://') || text.startsWith('https://')) {
        urlController.text = text;
        final uri = Uri.tryParse(text);
        if (uri != null && uri.pathSegments.isNotEmpty) {
          nameController.text = Uri.decodeComponent(uri.pathSegments.last);
        }
      }
    } catch (_) {}

    if (!context.mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.add_link_rounded),
            SizedBox(width: 10),
            Text('新建直链下载任务'),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: urlController,
                maxLines: 3,
                minLines: 2,
                decoration: InputDecoration(
                  labelText: 'HTTP / HTTPS 下载直链',
                  hintText: '粘贴文件直链或 OpenList /d/ 直链...',
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.paste_rounded),
                    tooltip: '粘贴剪贴板',
                    onPressed: () async {
                      final data = await Clipboard.getData(Clipboard.kTextPlain);
                      final text = data?.text?.trim() ?? '';
                      if (text.isNotEmpty) {
                        urlController.text = text;
                        final uri = Uri.tryParse(text);
                        if (uri != null &&
                            uri.pathSegments.isNotEmpty &&
                            nameController.text.isEmpty) {
                          nameController.text =
                              Uri.decodeComponent(uri.pathSegments.last);
                        }
                      }
                    },
                  ),
                ),
                onChanged: (val) {
                  final uri = Uri.tryParse(val.trim());
                  if (uri != null &&
                      uri.pathSegments.isNotEmpty &&
                      nameController.text.isEmpty) {
                    nameController.text =
                        Uri.decodeComponent(uri.pathSegments.last);
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: '保存文件名 (选填，留空自动识别)',
                  prefixIcon: Icon(Icons.insert_drive_file_outlined),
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
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.download_rounded, size: 18),
            label: const Text('加入下载队列'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final url = urlController.text.trim();
      if (url.isEmpty ||
          (!url.startsWith('http://') && !url.startsWith('https://'))) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('请输入以 http:// 或 https:// 开头的有效直链'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      }

      String filename = nameController.text.trim();
      if (filename.isEmpty) {
        final uri = Uri.tryParse(url);
        if (uri != null &&
            uri.pathSegments.isNotEmpty &&
            uri.pathSegments.last.isNotEmpty) {
          filename = Uri.decodeComponent(uri.pathSegments.last);
        } else {
          filename = 'file_${DateTime.now().millisecondsSinceEpoch}.bin';
        }
      }

      await DownloadManager.instance.enqueue(url: url, filename: filename);
      if (context.mounted) {
        setState(() => _selectedTab = 0);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已加入下载队列：$filename'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final downloadMgr = ref.watch(downloadManagerProvider);
    final activeTasks = downloadMgr.activeTasks;
    final completedTasks = downloadMgr.completedTasks;

    return Scaffold(
      appBar: AppBar(
        title: const Text('传输中心'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_link_rounded),
            tooltip: '新建直链下载',
            onPressed: () => _showNewUrlDownloadDialog(context),
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            tooltip: '批量操作',
            onSelected: (val) async {
              if (val == 'pause_all') {
                downloadMgr.pauseAll();
              } else if (val == 'resume_all') {
                downloadMgr.resumeAll();
              } else if (val == 'clear_completed') {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('清空已完成记录？'),
                    content:
                        const Text('将清空列表中的完成记录，已下载到本地手机的文件不会被删除。'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('取消'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('确认清空'),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  downloadMgr.clearCompleted();
                }
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'resume_all',
                child: Row(children: [
                  Icon(Icons.play_arrow_rounded, size: 20),
                  SizedBox(width: 8),
                  Text('全部开始 / 续传')
                ]),
              ),
              const PopupMenuItem(
                value: 'pause_all',
                child: Row(children: [
                  Icon(Icons.pause_rounded, size: 20),
                  SizedBox(width: 8),
                  Text('全部暂停')
                ]),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'clear_completed',
                child: Row(children: [
                  Icon(Icons.cleaning_services_rounded,
                      size: 20, color: Colors.red),
                  SizedBox(width: 8),
                  Text('清空已完成记录', style: TextStyle(color: Colors.red))
                ]),
              ),
            ],
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                segments: [
                  ButtonSegment<int>(
                    value: 0,
                    icon: const Icon(Icons.downloading_rounded),
                    label: Text('进行中 (${activeTasks.length})'),
                  ),
                  ButtonSegment<int>(
                    value: 1,
                    icon: const Icon(Icons.check_circle_outline_rounded),
                    label: Text('已完成 (${completedTasks.length})'),
                  ),
                ],
                selected: {_selectedTab},
                onSelectionChanged: (newSelection) {
                  setState(() => _selectedTab = newSelection.first);
                },
              ),
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: _selectedTab == 0
                  ? _buildActiveList(context, downloadMgr, activeTasks)
                  : _buildCompletedList(context, downloadMgr, completedTasks),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showNewUrlDownloadDialog(context),
        icon: const Icon(Icons.add_link_rounded),
        label: const Text('直链下载'),
      ),
    );
  }

  Widget _buildActiveList(
    BuildContext context,
    DownloadManager mgr,
    List<DownloadTask> tasks,
  ) {
    final colorScheme = Theme.of(context).colorScheme;

    if (tasks.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.downloading_rounded,
                size: 64, color: colorScheme.outlineVariant),
            const SizedBox(height: 12),
            Text(
              '暂无正在进行的下载任务',
              style: TextStyle(
                fontSize: 15,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '支持 3 任务并发队列、206 断点续传与进程重启自动恢复',
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.outline,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: tasks.length,
      itemBuilder: (context, index) {
        final task = tasks[index];
        final bool isPaused = task.status == DownloadStatus.paused;
        final bool isFailed = task.status == DownloadStatus.failed;
        final bool isPending = task.status == DownloadStatus.pending;
        final bool canResume = isPaused || isFailed;
        final bool canPause =
            task.status == DownloadStatus.downloading || isPending;

        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: isFailed
                          ? colorScheme.errorContainer
                          : isPending
                              ? colorScheme.secondaryContainer
                              : colorScheme.primaryContainer,
                      child: Icon(
                        isFailed
                            ? Icons.error_outline_rounded
                            : isPaused
                                ? Icons.pause_rounded
                                : isPending
                                    ? Icons.schedule_rounded
                                    : Icons.downloading_rounded,
                        color: isFailed
                            ? colorScheme.error
                            : isPending
                                ? colorScheme.onSecondaryContainer
                                : colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            task.filename,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            isFailed
                                ? '失败: ${task.errorMessage ?? "下载中断"}'
                                : '${task.speed}  •  ${task.progressSummary}',
                            style: TextStyle(
                              fontSize: 12,
                              color: isFailed
                                  ? colorScheme.error
                                  : isPaused
                                      ? colorScheme.tertiary
                                      : colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(
                        canResume
                            ? (isFailed
                                ? Icons.replay_rounded
                                : Icons.play_arrow_rounded)
                            : Icons.pause_rounded,
                        color: colorScheme.primary,
                      ),
                      tooltip: isFailed ? '重试' : (canResume ? '继续' : '暂停'),
                      onPressed: canPause
                          ? () => mgr.pauseTask(task.id)
                          : canResume
                              ? () => mgr.resumeTask(task.id)
                              : null,
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded),
                      tooltip: '取消并删除',
                      onPressed: () => mgr.removeTask(task.id),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: task.totalBytes > 0 ? task.progress : null,
                  borderRadius: BorderRadius.circular(4),
                  minHeight: 6,
                  color: isFailed ? colorScheme.error : null,
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '${(task.progress * 100).toStringAsFixed(1)}%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildCompletedList(
    BuildContext context,
    DownloadManager mgr,
    List<DownloadTask> tasks,
  ) {
    final colorScheme = Theme.of(context).colorScheme;

    if (tasks.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_outline_rounded,
                size: 64, color: colorScheme.outlineVariant),
            const SizedBox(height: 12),
            Text(
              '暂无已完成的下载记录',
              style: TextStyle(
                fontSize: 15,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 88),
      itemCount: tasks.length,
      itemBuilder: (context, index) {
        final task = tasks[index];

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: colorScheme.secondaryContainer,
              child: Icon(
                Icons.check_circle_rounded,
                color: colorScheme.onSecondaryContainer,
              ),
            ),
            title: Text(
              task.filename,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            subtitle: Text(
              '${task.totalBytes > 0 ? task.formattedTotalSize : task.formattedReceivedSize}  •  ${task.savePath}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.open_in_new_rounded),
                  tooltip: '打开文件',
                  color: colorScheme.primary,
                  onPressed: () async {
                    final res = await mgr.openFile(task.savePath);
                    if (context.mounted && res.message.isNotEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(res.message)),
                      );
                    }
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded),
                  tooltip: '移除记录',
                  onPressed: () => mgr.removeTask(task.id, deleteFile: false),
                ),
              ],
            ),
            onTap: () => mgr.openFile(task.savePath),
          ),
        );
      },
    );
  }
}

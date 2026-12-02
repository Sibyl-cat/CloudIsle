import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/download/download_manager.dart';
import '../../../../core/services/openlist_manager.dart';
import '../../../navigation/presentation/providers/navigation_provider.dart';
import '../../data/models/drive_account.dart';
import '../../data/models/drive_file.dart';
import '../providers/drive_provider.dart';
import '../widgets/add_account_dialog.dart';
import 'media_preview_page.dart';
import 'openlist_web_page.dart';

class DrivePage extends ConsumerStatefulWidget {
  const DrivePage({super.key});

  @override
  ConsumerState<DrivePage> createState() => _DrivePageState();
}

class _DrivePageState extends ConsumerState<DrivePage> {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _breadcrumbScrollController = ScrollController();

  @override
  void dispose() {
    _searchController.dispose();
    _breadcrumbScrollController.dispose();
    super.dispose();
  }

  void _showAddAccount(BuildContext context, {DriveAccount? initialAccount}) async {
    final newAccount = await showDialog<DriveAccount>(
      context: context,
      builder: (context) => AddAccountDialog(initialAccount: initialAccount),
    );
    if (newAccount != null) {
      ref.read(driveProvider.notifier).saveAccount(newAccount);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              initialAccount == null
                  ? '已成功连接网盘服务：${newAccount.name}'
                  : '已更新网盘配置并刷新连接：${newAccount.name}',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  /// 新建文件夹弹窗
  Future<void> _showCreateFolderDialog(BuildContext context) async {
    final controller = TextEditingController();
    final folderName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.create_new_folder_rounded),
            SizedBox(width: 10),
            Text('新建文件夹'),
          ],
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '文件夹名称',
            hintText: '请输入新文件夹名称',
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('创建'),
          ),
        ],
      ),
    );

    if (folderName != null && folderName.isNotEmpty) {
      try {
        await ref.read(driveProvider.notifier).createFolder(folderName);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('已创建文件夹：$folderName'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('创建失败: ${e.toString().replaceAll("Exception: ", "")}'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  /// 选择手机文件并上传到当前目录
  Future<void> _handleUploadFile(BuildContext context) async {
    final picked = await OpenListManager.pickFileForUpload();
    if (picked == null) return;

    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text('开始上传：${picked.name}'),
        behavior: SnackBarBehavior.floating,
      ),
    );

    try {
      await ref.read(driveProvider.notifier).uploadLocalFile(picked);
      if (context.mounted) {
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            content: Text('上传成功：${picked.name}'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            content: Text('上传失败: ${e.toString().replaceAll("Exception: ", "")}'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  /// 重命名弹窗
  Future<void> _showRenameDialog(BuildContext context, DriveFile file) async {
    final controller = TextEditingController(text: file.name);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.drive_file_rename_outline_rounded),
            SizedBox(width: 10),
            Text('重命名'),
          ],
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '新名称',
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );

    if (newName != null && newName.isNotEmpty && newName != file.name) {
      try {
        await ref.read(driveProvider.notifier).renameItem(file, newName);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('已重命名为：$newName'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('重命名失败: ${e.toString().replaceAll("Exception: ", "")}'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  /// 删除确认弹窗
  Future<void> _confirmDelete(BuildContext context, DriveFile file) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('确认删除？'),
        content: Text(
          '确定要从网盘中删除「${file.name}」吗？${file.isDir ? "\n文件夹内的所有内容都将被移除。" : ""}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await ref.read(driveProvider.notifier).deleteItems([file]);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('已删除：${file.name}'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('删除失败: ${e.toString().replaceAll("Exception: ", "")}'),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
      }
    }
  }

  /// Google MD3 风格的网盘账号切换与管理底栏
  void _showAccountManager(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return Consumer(
          builder: (context, ref, _) {
            final driveState = ref.watch(driveProvider);
            final notifier = ref.read(driveProvider.notifier);
            final colorScheme = Theme.of(context).colorScheme;

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.switch_account_rounded,
                            color: colorScheme.primary, size: 22),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            '切换网盘服务源',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            minimumSize: const Size(0, 34),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 6),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: const Text('添加远程 AList',
                              style: TextStyle(fontSize: 12.5)),
                          onPressed: () {
                            Navigator.pop(ctx);
                            _showAddAccount(context);
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: driveState.accounts.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, idx) {
                          final acc = driveState.accounts[idx];
                          final isCurrent =
                              acc.id == driveState.currentAccount?.id;
                          final isLocal =
                              acc.id == DriveAccount.localOpenList.id;

                          return Material(
                            color: isCurrent
                                ? colorScheme.secondaryContainer
                                    .withValues(alpha: 0.6)
                                : colorScheme.surfaceContainer,
                            borderRadius: BorderRadius.circular(16),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () {
                                notifier.switchAccount(acc);
                                Navigator.pop(ctx);
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 12),
                                child: Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 20,
                                      backgroundColor: isCurrent
                                          ? colorScheme.primary
                                          : colorScheme.surfaceContainerHighest,
                                      foregroundColor: isCurrent
                                          ? colorScheme.onPrimary
                                          : colorScheme.onSurfaceVariant,
                                      child: Icon(
                                        isLocal
                                            ? Icons.dns_rounded
                                            : Icons.cloud_rounded,
                                        size: 20,
                                      ),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  acc.name,
                                                  style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 15),
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                              ),
                                              if (isLocal) ...[
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                                  decoration: BoxDecoration(
                                                    color: Colors.green
                                                        .withValues(
                                                            alpha: 0.15),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                            6),
                                                  ),
                                                  child: const Text(
                                                    '本地内核',
                                                    style: TextStyle(
                                                        fontSize: 10,
                                                        color: Colors.green,
                                                        fontWeight:
                                                            FontWeight.bold),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            acc.serverUrl,
                                            style: TextStyle(
                                                fontSize: 12,
                                                color: colorScheme
                                                    .onSurfaceVariant),
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (!isLocal) ...[
                                      IconButton(
                                        icon: const Icon(Icons.sync_rounded, size: 20),
                                        tooltip: '刷新此账号 Token',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () async {
                                          final refreshed = await notifier.tryAutoRefreshToken(acc);
                                          if (context.mounted) {
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: Text(
                                                  refreshed != null
                                                      ? '已成功刷新「${acc.name}」的访问 Token！'
                                                      : '未能自动刷新 Token，请点击编辑检查账号密码',
                                                ),
                                                behavior: SnackBarBehavior.floating,
                                              ),
                                            );
                                          }
                                        },
                                      ),
                                      IconButton(
                                        icon: const Icon(Icons.edit_outlined, size: 20),
                                        tooltip: '编辑账号配置',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () {
                                          Navigator.pop(ctx);
                                          _showAddAccount(context, initialAccount: acc);
                                        },
                                      ),
                                    ],
                                    if (isCurrent)
                                      Icon(Icons.check_circle_rounded,
                                          color: colorScheme.primary, size: 22)
                                    else if (!isLocal)
                                      IconButton(
                                        icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            color: Colors.red),
                                        tooltip: '移除此账号',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () =>
                                            notifier.deleteAccount(acc.id),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _handleDownload(DriveFile file) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text('正在获取【${file.name}】直链...'),
        behavior: SnackBarBehavior.floating,
      ),
    );

    final url = await ref.read(driveProvider.notifier).getDownloadUrl(file);
    if (url == null || url.isEmpty) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        const SnackBar(
          content: Text('获取下载直链失败，请确认网盘文件状态或访问权限'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    try {
      await DownloadManager.instance.enqueue(
        url: url,
        filename: file.name,
        headers: ref.read(driveProvider.notifier).downloadHeadersFor(url),
      );
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text('已加入下载队列：${file.name}'),
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: '查看进度',
            onPressed: () {
              ref.read(navigationIndexProvider.notifier).state = 1;
            },
          ),
        ),
      );
    } catch (e) {
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(
        SnackBar(
          content: Text('创建下载任务失败: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// 点击文件时的智能媒体预览/播放分发
  void _handleFileTap(BuildContext context, DriveFile file, List<DriveFile> currentFiles) {
    if (file.isDir) {
      ref.read(driveProvider.notifier).enterFolder(file);
      return;
    }

    if (file.isImage) {
      final allImages = currentFiles.where((f) => f.isImage).toList();
      final idx = allImages.indexWhere((f) => f.path == file.path);
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ImageGalleryPreviewPage(
            imageFiles: allImages.isNotEmpty ? allImages : [file],
            initialIndex: idx >= 0 ? idx : 0,
          ),
        ),
      );
      return;
    }

    if (file.isVideo || file.isAudio) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => MediaStreamPlayerPage(file: file),
        ),
      );
      return;
    }

    if (file.isTextPreviewable) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => TextPreviewPage(file: file),
        ),
      );
      return;
    }

    _showFileOptions(context, file, currentFiles);
  }

  /// 右下角多功能新建/上传菜单
  void _showPlusActionSheet(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: Row(
                  children: [
                    Icon(Icons.add_circle_rounded, color: colorScheme.primary),
                    const SizedBox(width: 10),
                    const Text(
                      '当前目录操作与挂载',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: colorScheme.primaryContainer,
                  child: Icon(Icons.upload_file_rounded,
                      color: colorScheme.onPrimaryContainer),
                ),
                title: const Text('上传本机文件到当前目录',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('从手机存储选择照片、视频或文档上传到云盘'),
                onTap: () {
                  Navigator.pop(ctx);
                  _handleUploadFile(context);
                },
              ),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: colorScheme.secondaryContainer,
                  child: Icon(Icons.create_new_folder_rounded,
                      color: colorScheme.onSecondaryContainer),
                ),
                title: const Text('新建文件夹',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('在当前网盘路径下创建新目录'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showCreateFolderDialog(context);
                },
              ),
              const Divider(indent: 16, endIndent: 16),
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: colorScheme.tertiaryContainer,
                  child: Icon(Icons.storage_rounded,
                      color: colorScheme.onTertiaryContainer),
                ),
                title: const Text('挂载本机存储或新网盘驱动',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text('前往「引擎与挂载」一键挂载手机存储、夸克、阿里云盘等'),
                onTap: () {
                  Navigator.pop(ctx);
                  ref.read(navigationIndexProvider.notifier).state = 2;
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final driveState = ref.watch(driveProvider);
    final notifier = ref.read(driveProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Scaffold(
      body: SafeArea(
        child: NestedScrollView(
          headerSliverBuilder: (context, innerBoxIsScrolled) {
            return [
              // 1. Google Material 3 顶置搜索栏
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: _buildM3SearchBar(
                      context, driveState, notifier, colorScheme),
                ),
              ),

              // 2. 面包屑路径导航
              SliverToBoxAdapter(
                child: _buildM3Breadcrumbs(
                    context, driveState, notifier, colorScheme),
              ),

              // 3. 媒体分类快速筛选栏 (全部 / 视频 / 图片 / 音频 / 文档 / 压缩包)
              SliverToBoxAdapter(
                child: _buildCategoryFilterBar(driveState, notifier, colorScheme),
              ),
            ];
          },
          body: Column(
            children: [
              // 上传进度横幅
              if (driveState.isUploading)
                _buildUploadingBanner(driveState, colorScheme),

              // 跨盘复制/移动剪贴板粘贴横幅
              if (driveState.clipboard != null)
                _buildClipboardBanner(context, driveState, notifier, colorScheme),

              Expanded(
                child: RefreshIndicator(
                  onRefresh: () =>
                      notifier.loadCurrentDirectory(forceRefresh: true),
                  child: _buildBody(context, driveState),
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showPlusActionSheet(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('上传 / 新建'),
      ),
    );
  }

  Widget _buildUploadingBanner(DriveState state, ColorScheme colorScheme) {
    final pct = (state.uploadProgress * 100).toStringAsFixed(0);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '正在上传: ${state.uploadingFileName ?? ""} ($pct%)',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.bold),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: state.uploadProgress > 0 ? state.uploadProgress : null,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      ),
    );
  }

  Widget _buildClipboardBanner(
    BuildContext context,
    DriveState state,
    DriveNotifier notifier,
    ColorScheme colorScheme,
  ) {
    final clip = state.clipboard!;
    final actionLabel = clip.isMove ? '移动' : '跨盘复制';
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colorScheme.primary.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(
            clip.isMove ? Icons.drive_file_move_rounded : Icons.copy_rounded,
            size: 20,
            color: colorScheme.primary,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '待$actionLabel: ${clip.fileNames.first}${clip.fileNames.length > 1 ? " 等 ${clip.fileNames.length} 项" : ""}',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.bold),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '源目录: ${clip.srcDir} → 切换到目标目录后点击右侧粘贴',
                  style: TextStyle(
                      fontSize: 11, color: colorScheme.onSecondaryContainer),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          TextButton(
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            onPressed: () => notifier.clearClipboard(),
            child: const Text('取消'),
          ),
          FilledButton.tonal(
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            ),
            onPressed: () async {
              try {
                await notifier.pasteClipboardHere();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('$actionLabel任务已提交并刷新目录！'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                          '$actionLabel失败: ${e.toString().replaceAll("Exception: ", "")}'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              }
            },
            child: const Text('粘贴到此处',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryFilterBar(
    DriveState state,
    DriveNotifier notifier,
    ColorScheme colorScheme,
  ) {
    const items = [
      (DriveFileCategory.all, '全部', Icons.apps_rounded),
      (DriveFileCategory.video, '视频', Icons.movie_rounded),
      (DriveFileCategory.image, '图片', Icons.image_rounded),
      (DriveFileCategory.audio, '音频', Icons.headphones_rounded),
      (DriveFileCategory.document, '文档', Icons.description_rounded),
      (DriveFileCategory.archive, '安装包/压缩包', Icons.archive_rounded),
    ];

    return Container(
      height: 40,
      margin: const EdgeInsets.only(bottom: 4),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final (cat, label, icon) = items[index];
          final selected = state.selectedCategory == cat;
          return Center(
            child: FilterChip(
              selected: selected,
              showCheckmark: false,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              avatar: Icon(
                icon,
                size: 15,
                color: selected
                    ? colorScheme.onSecondaryContainer
                    : colorScheme.onSurfaceVariant,
              ),
              label: Text(label),
              visualDensity: VisualDensity.compact,
              onSelected: (_) => notifier.setCategory(cat),
            ),
          );
        },
      ),
    );
  }

  Widget _buildM3SearchBar(
    BuildContext context,
    DriveState driveState,
    DriveNotifier notifier,
    ColorScheme colorScheme,
  ) {
    final currentAccount = driveState.currentAccount;
    final accountName = currentAccount?.name ?? '本地';

    return Container(
      height: 54,
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.35),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 16),
          Icon(Icons.search_rounded,
              color: colorScheme.onSurfaceVariant, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _searchController,
              style: const TextStyle(fontSize: 15),
              decoration: InputDecoration(
                hintText: driveState.currentPath == '/'
                    ? '搜索云盘文件...'
                    : '在当前目录搜索...',
                hintStyle: TextStyle(
                    fontSize: 14,
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.8)),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                isDense: true,
              ),
              onChanged: (val) {
                notifier.setSearchQuery(val);
              },
            ),
          ),
          if (_searchController.text.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.clear_rounded, size: 20),
              tooltip: '清空关键词',
              visualDensity: VisualDensity.compact,
              onPressed: () {
                _searchController.clear();
                notifier.setSearchQuery('');
              },
            ),

          IconButton(
            icon: Icon(
              driveState.isGridView
                  ? Icons.view_list_rounded
                  : Icons.grid_view_rounded,
              size: 22,
            ),
            tooltip:
                driveState.isGridView ? '切换到列表视图' : '切换到网格视图',
            visualDensity: VisualDensity.compact,
            onPressed: () => notifier.toggleViewMode(),
          ),

          PopupMenuButton<String>(
            icon: const Icon(Icons.sort_rounded, size: 22),
            tooltip: '文件排序',
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            onSelected: (val) {
              switch (val) {
                case 'name_asc':
                  notifier.setSortOption(
                      FileSortField.name, SortOrder.ascending);
                  break;
                case 'name_desc':
                  notifier.setSortOption(
                      FileSortField.name, SortOrder.descending);
                  break;
                case 'time_desc':
                  notifier.setSortOption(
                      FileSortField.time, SortOrder.descending);
                  break;
                case 'time_asc':
                  notifier.setSortOption(
                      FileSortField.time, SortOrder.ascending);
                  break;
                case 'size_desc':
                  notifier.setSortOption(
                      FileSortField.size, SortOrder.descending);
                  break;
                case 'size_asc':
                  notifier.setSortOption(
                      FileSortField.size, SortOrder.ascending);
                  break;
              }
            },
            itemBuilder: (ctx) => [
              const PopupMenuItem(
                value: 'name_asc',
                child: Row(children: [
                  Icon(Icons.sort_by_alpha_rounded, size: 18),
                  SizedBox(width: 8),
                  Text('按名称升序 (A-Z)')
                ]),
              ),
              const PopupMenuItem(
                value: 'name_desc',
                child: Row(children: [
                  Icon(Icons.sort_by_alpha_rounded, size: 18),
                  SizedBox(width: 8),
                  Text('按名称降序 (Z-A)')
                ]),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'time_desc',
                child: Row(children: [
                  Icon(Icons.access_time_rounded, size: 18),
                  SizedBox(width: 8),
                  Text('按修改时间最新')
                ]),
              ),
              const PopupMenuItem(
                value: 'time_asc',
                child: Row(children: [
                  Icon(Icons.access_time_rounded, size: 18),
                  SizedBox(width: 8),
                  Text('按修改时间最早')
                ]),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: 'size_desc',
                child: Row(children: [
                  Icon(Icons.data_usage_rounded, size: 18),
                  SizedBox(width: 8),
                  Text('按文件从大到小')
                ]),
              ),
              const PopupMenuItem(
                value: 'size_asc',
                child: Row(children: [
                  Icon(Icons.data_usage_rounded, size: 18),
                  SizedBox(width: 8),
                  Text('按文件从小到大')
                ]),
              ),
            ],
          ),

          Padding(
            padding: const EdgeInsets.only(right: 8, left: 4),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => _showAccountManager(context),
              child: Tooltip(
                message: '当前服务源：$accountName (点击切换)',
                child: CircleAvatar(
                  radius: 17,
                  backgroundColor: colorScheme.primaryContainer,
                  foregroundColor: colorScheme.onPrimaryContainer,
                  child: Text(
                    accountName.isNotEmpty
                        ? accountName.characters.first
                        : '云',
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildM3Breadcrumbs(
    BuildContext context,
    DriveState driveState,
    DriveNotifier notifier,
    ColorScheme colorScheme,
  ) {
    final path = driveState.currentPath;
    final segments = path == '/' || path.isEmpty
        ? <String>[]
        : path.split('/').where((s) => s.isNotEmpty).toList();

    return Container(
      height: 42,
      margin: const EdgeInsets.only(top: 2, bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          if (notifier.canGoBack()) ...[
            IconButton(
              icon: const Icon(Icons.arrow_back_rounded, size: 20),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              style: IconButton.styleFrom(
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              tooltip: '返回上一级',
              onPressed: () => notifier.goBack(),
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: ListView(
              controller: _breadcrumbScrollController,
              scrollDirection: Axis.horizontal,
              children: [
                Center(
                  child: ActionChip(
                    avatar: const Icon(Icons.home_rounded, size: 15),
                    label: const Text('根目录'),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: segments.isEmpty
                        ? colorScheme.secondaryContainer
                        : colorScheme.surfaceContainerLow,
                    side: BorderSide(
                      color: segments.isEmpty
                          ? colorScheme.secondary
                          : colorScheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                    onPressed: () => notifier.jumpToPath('/'),
                  ),
                ),
                for (int i = 0; i < segments.length; i++) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Icon(Icons.chevron_right_rounded,
                        size: 16,
                        color: colorScheme.onSurfaceVariant
                            .withValues(alpha: 0.6)),
                  ),
                  Center(
                    child: ActionChip(
                      label: Text(segments[i]),
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor: i == segments.length - 1
                          ? colorScheme.primaryContainer
                          : colorScheme.surfaceContainerLow,
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: i == segments.length - 1
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: i == segments.length - 1
                            ? colorScheme.onPrimaryContainer
                            : colorScheme.onSurface,
                      ),
                      side: BorderSide(
                        color: i == segments.length - 1
                            ? colorScheme.primary
                            : colorScheme.outlineVariant.withValues(alpha: 0.4),
                      ),
                      onPressed: () {
                        final target =
                            '/${segments.sublist(0, i + 1).join('/')}';
                        notifier.jumpToPath(target);
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, DriveState state) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final notifier = ref.read(driveProvider.notifier);
    final isLocal = state.currentAccount?.id == DriveAccount.localOpenList.id;

    // 精简型本地内核状态横幅（仅在根目录或未授权时展示，减少深层目录视觉干扰）
    Widget openListBanner = const SizedBox.shrink();
    if (isLocal && (state.currentPath == '/' || state.isAuthExpired)) {
      openListBanner = Container(
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
              color: colorScheme.outlineVariant.withValues(alpha: 0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: Colors.green.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.dns_rounded,
                      size: 18, color: Colors.green),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              'OpenList 本地聚合引擎',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: colorScheme.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 6, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: Colors.green.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              '在线 :5244',
                              style: TextStyle(
                                  fontSize: 10,
                                  color: Colors.green,
                                  fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        '已挂载 ${state.mountedStorages.length} 个存储源 • 支持在线看片与跨盘互传',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11.5,
                            color: colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  ),
                  onPressed: () {
                    ref.read(navigationIndexProvider.notifier).state = 2;
                  },
                  icon: const Icon(Icons.tune_rounded, size: 15),
                  label: const Text('挂载管理', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            if (state.isAuthExpired) ...[
              const SizedBox(height: 10),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: colorScheme.errorContainer.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(Icons.lock_clock_rounded,
                        size: 16, color: colorScheme.error),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '需要同步管理员令牌以加载完整存储目录',
                        style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onErrorContainer),
                      ),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (context) => const OpenListWebPage()),
                        ).then((_) =>
                            notifier.loadCurrentDirectory(forceRefresh: true));
                      },
                      child: const Text('前往授权',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    }

    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.errorMessage != null) {
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          openListBanner,
          const SizedBox(height: 24),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.cloud_off_rounded,
                    size: 56, color: colorScheme.error),
                const SizedBox(height: 16),
                Text(
                  '目录访问提示',
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    state.errorMessage!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13, color: colorScheme.onSurfaceVariant),
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () async {
                        await notifier.tryAutoRefreshToken();
                        await notifier.loadCurrentDirectory(forceRefresh: true);
                      },
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('刷新 Token 并重试'),
                    ),
                    if (!isLocal && state.currentAccount != null) ...[
                      FilledButton.tonalIcon(
                        onPressed: () => _showAddAccount(
                          context,
                          initialAccount: state.currentAccount,
                        ),
                        icon: const Icon(Icons.edit_rounded),
                        label: const Text('编辑远程账号密码'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          final remoteUrl = state.currentAccount!.serverUrl.trim();
                          final cleanUrl = remoteUrl.endsWith('/')
                              ? remoteUrl.substring(0, remoteUrl.length - 1)
                              : remoteUrl;
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => OpenListWebPage(
                                initialUrl: '$cleanUrl/@manage',
                              ),
                            ),
                          ).then((_) =>
                              notifier.loadCurrentDirectory(forceRefresh: true));
                        },
                        icon: const Icon(Icons.vpn_key_rounded),
                        label: const Text('网页登录捕获 Token (2FA)'),
                      ),
                    ],
                    if (isLocal)
                      FilledButton.tonalIcon(
                        onPressed: () {
                          ref.read(navigationIndexProvider.notifier).state = 2;
                        },
                        icon: const Icon(Icons.storage_rounded),
                        label: const Text('前往引擎与挂载'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      );
    }

    final displayFiles = state.filteredFiles;

    if (displayFiles.isEmpty) {
      final isFilteredEmpty = (state.searchQuery.isNotEmpty ||
              state.selectedCategory != DriveFileCategory.all) &&
          state.files.isNotEmpty;
      final hasMountedStorages = isLocal && state.mountedStorages.isNotEmpty;

      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          openListBanner,
          const SizedBox(height: 28),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  isFilteredEmpty
                      ? Icons.filter_alt_off_rounded
                      : (hasMountedStorages
                          ? Icons.sync_problem_rounded
                          : (isLocal
                              ? Icons.add_to_drive_rounded
                              : Icons.folder_open_rounded)),
                  size: 60,
                  color: hasMountedStorages
                      ? Colors.orange
                      : colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  isFilteredEmpty
                      ? '当前筛选条件下没有匹配的文件'
                      : (hasMountedStorages
                          ? '已检测到挂载存储，点击下方按钮同步刷新'
                          : (isLocal
                              ? '尚未挂载任何存储源'
                              : '当前文件夹为空')),
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Text(
                    isFilteredEmpty
                        ? '可尝试切换上方的分类标签或清空搜索关键词'
                        : (hasMountedStorages
                            ? '后台已配置 ${state.mountedStorages.length} 个驱动：${state.mountedStorages.map((e) => e['mount_path'] ?? e['driver']).join(', ')}'
                            : (isLocal
                                ? '你可以一键挂载「手机本地存储」，或者挂载阿里云盘、夸克网盘、百度网盘、WebDAV 等。'
                                : '可点击右下角按钮上传文件或新建文件夹')),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13, color: colorScheme.onSurfaceVariant),
                  ),
                ),
                const SizedBox(height: 20),
                if (isFilteredEmpty)
                  FilledButton.tonalIcon(
                    onPressed: () {
                      _searchController.clear();
                      notifier.setSearchQuery('');
                      notifier.setCategory(DriveFileCategory.all);
                    },
                    icon: const Icon(Icons.clear_all_rounded),
                    label: const Text('重置筛选条件'),
                  )
                else if (isLocal)
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    alignment: WrapAlignment.center,
                    children: [
                      FilledButton.icon(
                        onPressed: () {
                          ref.read(navigationIndexProvider.notifier).state = 2;
                        },
                        icon: const Icon(Icons.rocket_launch_rounded),
                        label: const Text('一键挂载本机存储 / 网盘'),
                      ),
                      if (hasMountedStorages)
                        FilledButton.tonalIcon(
                          onPressed: () =>
                              notifier.loadCurrentDirectory(forceRefresh: true),
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('穿透刷新'),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      );
    }

    if (state.isGridView) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 88),
        children: [
          openListBanner,
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 0.88,
              ),
              itemCount: displayFiles.length,
              itemBuilder: (context, idx) {
                final file = displayFiles[idx];
                return _buildM3GridCard(
                    context, file, displayFiles, colorScheme);
              },
            ),
          ),
        ],
      );
    }

    final showBanner = isLocal && (state.currentPath == '/' || state.isAuthExpired);
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 88, top: 4),
      itemCount: displayFiles.length + (showBanner ? 1 : 0),
      itemBuilder: (context, index) {
        if (showBanner && index == 0) {
          return openListBanner;
        }
        final fileIndex = showBanner ? index - 1 : index;
        final file = displayFiles[fileIndex];

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: _buildM3ListCard(context, file, displayFiles, colorScheme),
        );
      },
    );
  }

  /// 构建支持缩略图的图标组件
  Widget _buildLeadingThumbnail(DriveFile file, {double size = 44}) {
    final hasThumb = file.thumb != null && file.thumb!.isNotEmpty;
    if (hasThumb && !file.isDir) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Image.network(
              file.thumb!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => _buildFallbackIcon(file, size),
            ),
            if (file.isVideo)
              Container(
                padding: const EdgeInsets.all(3),
                decoration: const BoxDecoration(
                  color: Colors.black54,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  size: 16,
                  color: Colors.white,
                ),
              ),
          ],
        ),
      );
    }
    return _buildFallbackIcon(file, size);
  }

  Widget _buildFallbackIcon(DriveFile file, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: file.iconColor.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(file.icon, color: file.iconColor, size: size * 0.55),
    );
  }

  Widget _buildM3ListCard(
    BuildContext context,
    DriveFile file,
    List<DriveFile> currentFiles,
    ColorScheme colorScheme,
  ) {
    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 14, right: 6, top: 2, bottom: 2),
        leading: _buildLeadingThumbnail(file, size: 44),
        title: Text(
          file.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        subtitle: Text(
          file.isDir
              ? (file.formattedDate.isNotEmpty
                  ? '文件夹  •  ${file.formattedDate}'
                  : '文件夹')
              : '${file.formattedSize}${file.formattedDate.isNotEmpty ? "  •  ${file.formattedDate}" : ""}',
          style: TextStyle(
            fontSize: 12,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!file.isDir && (file.isVideo || file.isAudio))
              IconButton(
                icon: const Icon(Icons.play_circle_outline_rounded, size: 22),
                tooltip: '立即播放',
                color: colorScheme.primary,
                visualDensity: VisualDensity.compact,
                onPressed: () => _handleFileTap(context, file, currentFiles),
              ),
            IconButton(
              icon: const Icon(Icons.more_vert_rounded, size: 20),
              tooltip: '更多操作',
              visualDensity: VisualDensity.compact,
              onPressed: () => _showFileOptions(context, file, currentFiles),
            ),
          ],
        ),
        onTap: () => _handleFileTap(context, file, currentFiles),
        onLongPress: () => _showFileOptions(context, file, currentFiles),
      ),
    );
  }

  Widget _buildM3GridCard(
    BuildContext context,
    DriveFile file,
    List<DriveFile> currentFiles,
    ColorScheme colorScheme,
  ) {
    final hasThumb = file.thumb != null && file.thumb!.isNotEmpty && !file.isDir;

    return Card(
      elevation: 0,
      color: colorScheme.surfaceContainerLow,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => _handleFileTap(context, file, currentFiles),
        onLongPress: () => _showFileOptions(context, file, currentFiles),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: hasThumb
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.network(
                              file.thumb!,
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Center(
                                child: _buildFallbackIcon(file, 48),
                              ),
                            ),
                            Positioned(
                              top: 4,
                              right: 4,
                              child: Material(
                                color: Colors.black54,
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: () =>
                                      _showFileOptions(context, file, currentFiles),
                                  child: const Padding(
                                    padding: EdgeInsets.all(4),
                                    child: Icon(Icons.more_horiz_rounded,
                                        size: 16, color: Colors.white),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          _buildFallbackIcon(file, 42),
                          IconButton(
                            icon: const Icon(Icons.more_vert_rounded, size: 18),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 30,
                              minHeight: 30,
                            ),
                            style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () =>
                                _showFileOptions(context, file, currentFiles),
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 8),
              Text(
                file.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const SizedBox(height: 2),
              Text(
                file.isDir ? '文件夹' : file.formattedSize,
                style: TextStyle(
                    fontSize: 11, color: colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 全能文件/文件夹操作底栏（预览/外置播放/下载/跨盘复制/移动/重命名/删除）
  void _showFileOptions(
    BuildContext context,
    DriveFile file,
    List<DriveFile> currentFiles,
  ) {
    final notifier = ref.read(driveProvider.notifier);
    final colorScheme = Theme.of(context).colorScheme;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: _buildLeadingThumbnail(file, size: 42),
                  title: Text(
                    file.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  subtitle: Text(
                    file.isDir
                        ? '目录路径: ${file.path}'
                        : '${file.formattedSize}  •  ${file.formattedDate}',
                  ),
                ),
                const Divider(indent: 16, endIndent: 16),

                // 针对媒体与文档提供在线打开/外置播放
                if (!file.isDir &&
                    (file.isVideo ||
                        file.isAudio ||
                        file.isImage ||
                        file.isTextPreviewable))
                  ListTile(
                    leading: Icon(
                      file.isVideo || file.isAudio
                          ? Icons.play_circle_fill_rounded
                          : Icons.visibility_rounded,
                      color: colorScheme.primary,
                    ),
                    title: Text(
                      file.isVideo || file.isAudio
                          ? '内置流媒体在线播放'
                          : '在线预览查看',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      _handleFileTap(context, file, currentFiles);
                    },
                  ),

                if (!file.isDir && (file.isVideo || file.isAudio))
                  ListTile(
                    leading: const Icon(Icons.open_in_new_rounded),
                    title: const Text('使用外部播放器打开 (VLC / MX / MPV)'),
                    onTap: () async {
                      Navigator.pop(ctx);
                      final url = await notifier.getDownloadUrl(file);
                      if (url != null && url.isNotEmpty) {
                        await OpenListManager.openWithExternalPlayer(
                          url: url,
                          mimeType: file.mimeType,
                          title: file.name,
                        );
                      }
                    },
                  ),

                if (!file.isDir) ...[
                  ListTile(
                    leading: const Icon(Icons.download_rounded),
                    title: const Text('高速下载到手机'),
                    onTap: () {
                      Navigator.pop(ctx);
                      _handleDownload(file);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.link_rounded),
                    title: const Text('复制文件直链'),
                    onTap: () async {
                      Navigator.pop(ctx);
                      final url = await notifier.getDownloadUrl(file);
                      if (url != null && url.isNotEmpty) {
                        await Clipboard.setData(ClipboardData(text: url));
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('已复制直链到剪贴板！'),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                        }
                      }
                    },
                  ),
                ],

                const Divider(indent: 16, endIndent: 16),

                // 文件与目录管理操作（跨盘复制、移动、重命名、删除）
                ListTile(
                  leading: const Icon(Icons.copy_rounded),
                  title: const Text('复制到其他目录 / 跨网盘互传'),
                  subtitle: const Text('支持在不同挂载网盘之间由本地引擎直接流式复制'),
                  onTap: () {
                    Navigator.pop(ctx);
                    notifier.copyOrCutToClipboard([file], isMove: false);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('已选择「${file.name}」，请进入目标网盘目录后点击顶部“粘贴到此处”'),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.drive_file_move_outline),
                  title: const Text('移动到其他目录'),
                  onTap: () {
                    Navigator.pop(ctx);
                    notifier.copyOrCutToClipboard([file], isMove: true);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('已剪切「${file.name}」，请进入目标目录后点击顶部“粘贴到此处”'),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.drive_file_rename_outline_rounded),
                  title: const Text('重命名'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showRenameDialog(context, file);
                  },
                ),
                ListTile(
                  leading: Icon(Icons.delete_outline_rounded,
                      color: colorScheme.error),
                  title: Text('删除',
                      style: TextStyle(color: colorScheme.error)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _confirmDelete(context, file);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

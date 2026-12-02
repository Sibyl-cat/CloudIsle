import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../../core/services/openlist_manager.dart';
import '../../data/models/drive_account.dart';
import '../../data/models/drive_file.dart';
import '../../data/services/alist_service.dart';

enum FileSortField { name, size, time }

enum SortOrder { ascending, descending }

class DriveClipboard {
  final String srcDir;
  final List<String> fileNames;
  final bool isMove; // true: 移动, false: 复制(支持跨网盘存储互传)

  const DriveClipboard({
    required this.srcDir,
    required this.fileNames,
    required this.isMove,
  });
}

class DriveState {
  final List<DriveAccount> accounts;
  final DriveAccount? currentAccount;
  final String currentPath;
  final List<DriveFile> files;
  final bool isLoading;
  final String? errorMessage;
  final String searchQuery;
  final DriveFileCategory selectedCategory;
  final FileSortField sortField;
  final SortOrder sortOrder;
  final List<Map<String, dynamic>> mountedStorages;
  final bool isLocalServiceOnline;
  final bool isGridView;
  final bool isAuthExpired;
  final DriveClipboard? clipboard;
  final bool isUploading;
  final double uploadProgress;
  final String? uploadingFileName;

  const DriveState({
    this.accounts = const [],
    this.currentAccount,
    this.currentPath = '/',
    this.files = const [],
    this.isLoading = false,
    this.errorMessage,
    this.searchQuery = '',
    this.selectedCategory = DriveFileCategory.all,
    this.sortField = FileSortField.name,
    this.sortOrder = SortOrder.ascending,
    this.mountedStorages = const [],
    this.isLocalServiceOnline = false,
    this.isGridView = false,
    this.isAuthExpired = false,
    this.clipboard,
    this.isUploading = false,
    this.uploadProgress = 0.0,
    this.uploadingFileName,
  });

  /// 获取过滤（搜索关键词 + 分类筛选）并排序后的文件列表
  List<DriveFile> get filteredFiles {
    var list = files;
    if (selectedCategory != DriveFileCategory.all) {
      list = list.where((f) => f.matchesCategory(selectedCategory)).toList();
    }
    if (searchQuery.isNotEmpty) {
      final q = searchQuery.toLowerCase();
      list = list.where((f) => f.name.toLowerCase().contains(q)).toList();
    }

    final sorted = List<DriveFile>.of(list);
    sorted.sort((a, b) {
      // 文件夹始终置顶展示
      if (a.isDir && !b.isDir) return -1;
      if (!a.isDir && b.isDir) return 1;

      int cmp = 0;
      switch (sortField) {
        case FileSortField.name:
          cmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
          break;
        case FileSortField.size:
          cmp = a.size.compareTo(b.size);
          break;
        case FileSortField.time:
          final aTime = a.modified ?? DateTime.fromMillisecondsSinceEpoch(0);
          final bTime = b.modified ?? DateTime.fromMillisecondsSinceEpoch(0);
          cmp = aTime.compareTo(bTime);
          break;
      }
      return sortOrder == SortOrder.ascending ? cmp : -cmp;
    });

    return sorted;
  }

  DriveState copyWith({
    List<DriveAccount>? accounts,
    DriveAccount? currentAccount,
    String? currentPath,
    List<DriveFile>? files,
    bool? isLoading,
    String? errorMessage,
    String? searchQuery,
    DriveFileCategory? selectedCategory,
    FileSortField? sortField,
    SortOrder? sortOrder,
    List<Map<String, dynamic>>? mountedStorages,
    bool? isLocalServiceOnline,
    bool? isGridView,
    bool? isAuthExpired,
    DriveClipboard? clipboard,
    bool clearClipboard = false,
    bool? isUploading,
    double? uploadProgress,
    String? uploadingFileName,
  }) {
    return DriveState(
      accounts: accounts ?? this.accounts,
      currentAccount: currentAccount ?? this.currentAccount,
      currentPath: currentPath ?? this.currentPath,
      files: files ?? this.files,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: errorMessage,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedCategory: selectedCategory ?? this.selectedCategory,
      sortField: sortField ?? this.sortField,
      sortOrder: sortOrder ?? this.sortOrder,
      mountedStorages: mountedStorages ?? this.mountedStorages,
      isLocalServiceOnline: isLocalServiceOnline ?? this.isLocalServiceOnline,
      isGridView: isGridView ?? this.isGridView,
      isAuthExpired: isAuthExpired ?? this.isAuthExpired,
      clipboard: clearClipboard ? null : (clipboard ?? this.clipboard),
      isUploading: isUploading ?? this.isUploading,
      uploadProgress: uploadProgress ?? this.uploadProgress,
      uploadingFileName: uploadingFileName ?? this.uploadingFileName,
    );
  }
}

class DriveNotifier extends StateNotifier<DriveState> {
  final AlistService _service = AlistService();

  DriveNotifier() : super(const DriveState()) {
    init();
  }

  AlistService get service => _service;

  Future<void> init() async {
    // 1. 异步拉起本地内置 OpenList 服务
    try {
      final status = await OpenListManager.startServer();
      state = state.copyWith(isLocalServiceOnline: status.isRunning);
    } catch (_) {
      state = state.copyWith(isLocalServiceOnline: false);
    }

    // 2. 加载用户偏好的视图模式 (列表/网格)
    try {
      final prefs = await SharedPreferences.getInstance();
      final isGrid = prefs.getBool('drive_view_grid') ?? false;
      state = state.copyWith(isGridView: isGrid);
    } catch (_) {}

    // 3. 加载本地持久化账号列表（包含已保存的长期 Token）
    await loadAccounts();

    // 4. Token 智能鉴权（无 Token 或旧 Token 失效时，自动使用已保存的管理员密码静默登录刷新，避免启动即弹出授权提示）
    final current = state.currentAccount;
    if (current != null && current.id == DriveAccount.localOpenList.id) {
      bool isValid = false;
      if (current.token.isNotEmpty) {
        isValid = await _service.checkTokenValid(account: current);
      }
      if (!isValid) {
        final refreshed = await tryAutoRefreshToken(current);
        state = state.copyWith(isAuthExpired: refreshed == null);
      } else {
        state = state.copyWith(isAuthExpired: false);
      }
    }

    // 5. 加载文件列表
    await loadCurrentDirectory(forceRefresh: true);
  }

  void toggleViewMode() async {
    final nextMode = !state.isGridView;
    state = state.copyWith(isGridView: nextMode);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('drive_view_grid', nextMode);
    } catch (_) {}
  }

  void setSearchQuery(String query) {
    state = state.copyWith(searchQuery: query.trim());
  }

  void setCategory(DriveFileCategory category) {
    state = state.copyWith(selectedCategory: category);
  }

  void setSortOption(FileSortField field, SortOrder order) {
    state = state.copyWith(sortField: field, sortOrder: order);
  }

  Future<void> loadAccounts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final str = prefs.getString('drive_accounts_v1');
      List<DriveAccount> list = [];
      if (str != null) {
        final List data = jsonDecode(str);
        list = data
            .map((e) => DriveAccount.fromJson(e as Map<String, dynamic>))
            .toList();
      }

      if (!list.any((a) => a.id == DriveAccount.localOpenList.id)) {
        list.insert(0, DriveAccount.localOpenList);
      }
      list.removeWhere((a) => a.id == 'demo_drive');

      state = state.copyWith(
        accounts: list,
        currentAccount: list.first,
      );
    } catch (_) {
      final list = [DriveAccount.localOpenList];
      state = state.copyWith(
        accounts: list,
        currentAccount: list.first,
      );
    }
  }

  /// 手动或通过网页 LocalStorage 同步最新 Token（无感自动持久化，支持指定目标账号 ID 防串号）
  Future<void> updateAccountToken(
    String token, {
    String? targetAccountId,
    bool reloadDirectory = true,
  }) async {
    final targetId = targetAccountId ?? state.currentAccount?.id;
    if (targetId == null || token.isEmpty) return;

    DriveAccount? updatedCurrent = state.currentAccount;
    final updatedList = state.accounts.map((a) {
      if (a.id == targetId) {
        final next = a.copyWith(token: token);
        if (updatedCurrent?.id == targetId) {
          updatedCurrent = next;
        }
        return next;
      }
      return a;
    }).toList();

    final isCurrentTarget = state.currentAccount?.id == targetId;
    state = state.copyWith(
      accounts: updatedList,
      currentAccount: updatedCurrent,
      isAuthExpired: isCurrentTarget ? false : state.isAuthExpired,
      errorMessage: isCurrentTarget ? null : state.errorMessage,
    );

    await _persistAccounts(updatedList);
    if (reloadDirectory && isCurrentTarget) {
      await loadCurrentDirectory(forceRefresh: true);
    }
  }

  /// 当本地或远程 OpenList 的 Token 过期时，利用已保存的账号密码静默重登刷新 Token（最多单次，防爆破）
  Future<DriveAccount?> tryAutoRefreshToken(
      [DriveAccount? targetAccount]) async {
    final account = targetAccount ?? state.currentAccount;
    if (account == null) return null;

    final isLocal = account.id == DriveAccount.localOpenList.id;
    String username = account.username.trim();
    String password = account.password;

    if (isLocal) {
      username = username.isNotEmpty ? username : 'admin';
      if (password.isEmpty) {
        password = await OpenListManager.getAdminPassword();
      }
    }

    // 如果远程账号没有保存用户名或密码，无法自动重登
    if (username.isEmpty || password.isEmpty) {
      return null;
    }

    try {
      final newToken = await _service.login(
        serverUrl: account.serverUrl,
        username: username,
        password: password,
      );
      if (newToken.isEmpty) return null;

      final updatedAcc = account.copyWith(
        username: username,
        password: password,
        token: newToken,
      );
      final updatedList = state.accounts.map((a) {
        return a.id == account.id ? updatedAcc : a;
      }).toList();

      state = state.copyWith(
        accounts: updatedList,
        currentAccount: state.currentAccount?.id == account.id
            ? updatedAcc
            : state.currentAccount,
        isAuthExpired: false,
        errorMessage: null,
      );
      await _persistAccounts(updatedList);
      return updatedAcc;
    } catch (_) {
      return null;
    }
  }

  /// 包装任意需要鉴权的网盘请求：遇到 Token 过期时自动静默续签并透明重试一次
  Future<T> _runWithAutoTokenRefresh<T>(
    Future<T> Function(DriveAccount account) action,
  ) async {
    final current = state.currentAccount;
    if (current == null) {
      throw Exception('未选择网盘账号');
    }

    try {
      return await action(current);
    } catch (e) {
      if (AlistService.isAuthError(e)) {
        final refreshed = await tryAutoRefreshToken(current);
        if (refreshed != null) {
          return await action(refreshed);
        }
      }
      rethrow;
    }
  }

  /// 用户主动在客户端输入或重置本地管理员密码并同步登录
  Future<bool> loginWithAdminPassword(String password) async {
    final localAcc = state.accounts.firstWhere(
      (a) => a.id == DriveAccount.localOpenList.id,
      orElse: () => DriveAccount.localOpenList,
    );

    try {
      final token = await _service.login(
        serverUrl: localAcc.serverUrl,
        username: 'admin',
        password: password,
      );

      await OpenListManager.setAdminPassword(password);
      await updateAccountToken(
        token,
        targetAccountId: DriveAccount.localOpenList.id,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        errorMessage: e.toString().replaceAll('Exception: ', ''),
      );
      return false;
    }
  }

  Future<void> _persistAccounts(List<DriveAccount> list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'drive_accounts_v1',
        jsonEncode(list.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  Future<void> saveAccount(DriveAccount account) async {
    final existingIndex = state.accounts.indexWhere((a) => a.id == account.id);
    List<DriveAccount> updated = List.from(state.accounts);
    if (existingIndex != -1) {
      updated[existingIndex] = account;
    } else {
      updated.add(account);
    }

    state = state.copyWith(
      accounts: updated,
      currentAccount: account,
      currentPath: '/',
      clearClipboard: true,
    );

    await _persistAccounts(updated);
    await loadCurrentDirectory(forceRefresh: true);
  }

  Future<void> deleteAccount(String accountId) async {
    if (accountId == DriveAccount.localOpenList.id) return;

    final updated = state.accounts.where((a) => a.id != accountId).toList();
    final newCurrent = state.currentAccount?.id == accountId
        ? updated.first
        : state.currentAccount;

    state = state.copyWith(
      accounts: updated,
      currentAccount: newCurrent,
      currentPath: '/',
      files: [],
      clearClipboard: true,
    );

    await _persistAccounts(updated);
    await loadCurrentDirectory(forceRefresh: true);
  }

  Future<void> switchAccount(DriveAccount account) async {
    state = state.copyWith(
      currentAccount: account,
      currentPath: '/',
      files: [],
      searchQuery: '',
      isAuthExpired: false,
      clearClipboard: true,
    );
    await loadCurrentDirectory(forceRefresh: true);
  }

  int _loadSeq = 0;

  /// 加载当前目录下的文件（支持 forceRefresh 穿透服务端缓存，Token 过期自动无感重登续期）
  Future<void> loadCurrentDirectory({bool forceRefresh = false}) async {
    final account = state.currentAccount;
    if (account == null) return;

    // 请求序号：快速切换目录时，只采纳最后一次请求的结果，丢弃先发后到的旧响应
    final seq = ++_loadSeq;
    final requestPath = state.currentPath;
    state = state.copyWith(isLoading: true, errorMessage: null);

    try {
      // 如果账号配置了用户名密码但当前尚未持有 Token，先自动获取一次
      if (account.token.isEmpty &&
          account.username.isNotEmpty &&
          account.password.isNotEmpty) {
        await tryAutoRefreshToken(account);
      }

      final files = await _runWithAutoTokenRefresh(
        (acc) => _service.listFiles(
          account: acc,
          path: requestPath,
          refresh: forceRefresh,
        ),
      );

      if (seq != _loadSeq) return;
      state = state.copyWith(
        files: files,
        isLoading: false,
        isLocalServiceOnline: true,
        isAuthExpired: false,
      );

      if (state.currentPath == '/' || state.currentPath.isEmpty) {
        refreshMountedStorages();
      }
    } catch (e) {
      if (seq != _loadSeq) return;
      final errStr = e.toString().replaceAll('Exception: ', '');
      final isAuthError = AlistService.isAuthError(e) ||
          errStr.contains('Too many failed login');

      state = state.copyWith(
        isLoading: false,
        errorMessage: errStr,
        isAuthExpired: isAuthError,
      );
      refreshMountedStorages();
    }
  }

  /// 获取本地 OpenList 后台已绑定的所有存储驱动
  Future<void> refreshMountedStorages() async {
    var localAcc = state.accounts.firstWhere(
      (a) => a.id == DriveAccount.localOpenList.id,
      orElse: () => DriveAccount.localOpenList,
    );
    if (localAcc.token.isEmpty) {
      final refreshed = await tryAutoRefreshToken(localAcc);
      if (refreshed != null) {
        localAcc = refreshed;
      } else {
        return;
      }
    }

    try {
      final list = await _service.getStorageList(account: localAcc);
      state = state.copyWith(mountedStorages: list);
    } catch (e) {
      if (AlistService.isAuthError(e)) {
        final refreshed = await tryAutoRefreshToken(localAcc);
        if (refreshed != null) {
          try {
            final list = await _service.getStorageList(account: refreshed);
            state = state.copyWith(mountedStorages: list);
          } catch (_) {}
        }
      }
    }
  }

  /// 新建文件夹
  Future<void> createFolder(String folderName) async {
    final cleanName = folderName.trim();
    if (cleanName.isEmpty) return;

    final targetPath = state.currentPath == '/'
        ? '/$cleanName'
        : '${state.currentPath}/$cleanName';

    await _runWithAutoTokenRefresh(
      (acc) => _service.makeDir(account: acc, path: targetPath),
    );
    await loadCurrentDirectory(forceRefresh: true);
  }

  /// 重命名文件或文件夹
  Future<void> renameItem(DriveFile file, String newName) async {
    final cleanName = newName.trim();
    if (cleanName.isEmpty || cleanName == file.name) return;

    await _runWithAutoTokenRefresh(
      (acc) => _service.renameFile(
        account: acc,
        path: file.path,
        newName: cleanName,
      ),
    );
    await loadCurrentDirectory(forceRefresh: true);
  }

  /// 删除文件或文件夹
  Future<void> deleteItems(List<DriveFile> targets) async {
    if (targets.isEmpty) return;

    await _runWithAutoTokenRefresh(
      (acc) => _service.removeFiles(
        account: acc,
        dir: state.currentPath,
        names: targets.map((e) => e.name).toList(),
      ),
    );
    await loadCurrentDirectory(forceRefresh: true);
  }

  /// 将文件加入网盘剪贴板（用于移动或跨网盘复制互传）
  void copyOrCutToClipboard(List<DriveFile> files, {required bool isMove}) {
    if (files.isEmpty) return;
    state = state.copyWith(
      clipboard: DriveClipboard(
        srcDir: state.currentPath,
        fileNames: files.map((e) => e.name).toList(),
        isMove: isMove,
      ),
    );
  }

  void clearClipboard() {
    state = state.copyWith(clearClipboard: true);
  }

  /// 粘贴剪贴板中的文件到当前目录（支持跨存储复制/移动）
  Future<void> pasteClipboardHere() async {
    final clip = state.clipboard;
    if (clip == null) return;

    if (clip.srcDir == state.currentPath) {
      throw Exception('源目录与目标目录相同，请切换到其他目录再粘贴');
    }

    await _runWithAutoTokenRefresh((acc) async {
      if (clip.isMove) {
        await _service.moveFiles(
          account: acc,
          srcDir: clip.srcDir,
          dstDir: state.currentPath,
          names: clip.fileNames,
        );
      } else {
        await _service.copyFiles(
          account: acc,
          srcDir: clip.srcDir,
          dstDir: state.currentPath,
          names: clip.fileNames,
        );
      }
    });

    state = state.copyWith(clearClipboard: true);
    await loadCurrentDirectory(forceRefresh: true);
  }

  /// 上传手机本地文件到当前网盘目录
  Future<void> uploadLocalFile(PickedUploadFile pickedFile) async {
    final remotePath = state.currentPath == '/'
        ? '/${pickedFile.name}'
        : '${state.currentPath}/${pickedFile.name}';

    state = state.copyWith(
      isUploading: true,
      uploadProgress: 0.0,
      uploadingFileName: pickedFile.name,
    );

    try {
      await _runWithAutoTokenRefresh(
        (acc) => _service.uploadFile(
          account: acc,
          localFilePath: pickedFile.path,
          remoteTargetPath: remotePath,
          onSendProgress: (sent, total) {
            if (total > 0) {
              state = state.copyWith(
                uploadProgress: (sent / total).clamp(0.0, 1.0),
              );
            }
          },
        ),
      );
      state = state.copyWith(
        isUploading: false,
        uploadProgress: 1.0,
        uploadingFileName: null,
      );
      await loadCurrentDirectory(forceRefresh: true);
    } catch (e) {
      state = state.copyWith(
        isUploading: false,
        uploadProgress: 0.0,
        uploadingFileName: null,
      );
      rethrow;
    }
  }

  /// 确保本地内置账号拥有有效的管理员 Token（缺失或已过期时用保存的密码自动重新登录）
  Future<DriveAccount> ensureLocalAdminToken() async {
    var account = state.accounts.firstWhere(
      (a) => a.id == DriveAccount.localOpenList.id,
      orElse: () => DriveAccount.localOpenList,
    );
    final valid = account.token.isNotEmpty &&
        await _service.checkTokenValid(account: account);
    if (!valid) {
      final pwd = await OpenListManager.getAdminPassword();
      final token = await _service.login(
        serverUrl: account.serverUrl,
        username: 'admin',
        password: pwd,
      );
      await updateAccountToken(
        token,
        targetAccountId: DriveAccount.localOpenList.id,
        reloadDirectory: false,
      );
      account = account.copyWith(token: token);
    }
    return account;
  }

  /// 一键将手机本地存储目录挂载到 OpenList
  Future<void> quickMountPhoneStorage({
    String mountPath = '/手机内部存储',
    String localRootPath = '/storage/emulated/0',
    String remark = '本机存储空间',
  }) async {
    final account = await ensureLocalAdminToken();
    await _service.createLocalStorageMount(
      account: account,
      mountPath: mountPath,
      localRootPath: localRootPath,
      remark: remark,
    );
    await refreshMountedStorages();
    await loadCurrentDirectory(forceRefresh: true);
  }

  /// 一键在本地 OpenList 挂载远程 WebDAV 存储
  Future<void> quickMountWebDav({
    required String mountPath,
    required String address,
    required String username,
    required String password,
    String rootFolderPath = '/',
    String remark = 'WebDAV 网盘',
  }) async {
    final account = await ensureLocalAdminToken();
    await _service.createWebDavStorageMount(
      account: account,
      mountPath: mountPath,
      address: address,
      username: username,
      password: password,
      rootFolderPath: rootFolderPath,
      remark: remark,
    );
    await refreshMountedStorages();
    await loadCurrentDirectory(forceRefresh: true);
  }

  /// 删除已挂载的存储驱动
  Future<void> removeMountedStorage(int storageId) async {
    final account = await ensureLocalAdminToken();
    await _service.deleteStorageMount(
      account: account,
      storageId: storageId,
    );
    await refreshMountedStorages();
    await loadCurrentDirectory(forceRefresh: true);
  }

  void enterFolder(DriveFile folder) {
    if (!folder.isDir) return;
    state = state.copyWith(currentPath: folder.path, searchQuery: '');
    loadCurrentDirectory(forceRefresh: false);
  }

  void jumpToPath(String path) {
    if (state.currentPath == path) return;
    state = state.copyWith(currentPath: path, searchQuery: '');
    loadCurrentDirectory(forceRefresh: false);
  }

  bool canGoBack() => state.currentPath != '/' && state.currentPath.isNotEmpty;

  void goBack() {
    if (!canGoBack()) return;
    final path = state.currentPath;
    final lastSlash = path.lastIndexOf('/');
    if (lastSlash <= 0) {
      state = state.copyWith(currentPath: '/', searchQuery: '');
    } else {
      state = state.copyWith(
          currentPath: path.substring(0, lastSlash), searchQuery: '');
    }
    loadCurrentDirectory(forceRefresh: false);
  }

  /// 为下载请求生成附加请求头：仅当直链指向当前账号所在的 OpenList 服务器时才附带 Token，
  /// 避免把 OpenList 管理员 Token 发送给第三方网盘 CDN（同时部分 CDN 的签名直链遇到 Authorization 头会直接返回 400/403）
  Map<String, dynamic>? downloadHeadersFor(String url) {
    final account = state.currentAccount;
    if (account == null || account.token.isEmpty) return null;
    final target = Uri.tryParse(url);
    var serverStr = account.serverUrl.trim();
    if (!serverStr.startsWith('http://') && !serverStr.startsWith('https://')) {
      serverStr = 'http://$serverStr';
    }
    final server = Uri.tryParse(serverStr);
    if (target == null || server == null) return null;
    final sameOrigin = target.host == server.host && target.port == server.port;
    return sameOrigin ? {'Authorization': account.token} : null;
  }

  Future<String?> getDownloadUrl(DriveFile file) async {
    if (file.rawUrl != null && file.rawUrl!.isNotEmpty) {
      return file.rawUrl;
    }
    try {
      return await _runWithAutoTokenRefresh(
        (acc) => _service.getDownloadUrl(account: acc, filePath: file.path),
      );
    } catch (_) {
      return null;
    }
  }
}

final driveProvider = StateNotifierProvider<DriveNotifier, DriveState>((ref) {
  return DriveNotifier();
});

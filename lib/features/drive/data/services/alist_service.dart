import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/services/openlist_manager.dart';
import '../models/drive_account.dart';
import '../models/drive_file.dart';

class AlistService {
  final Dio _dio = ApiClient.dio;

  /// 判断异常是否属于 Token 过期或未授权错误
  static bool isAuthError(Object error) {
    final msg = error.toString().toLowerCase();
    return msg.contains('401') ||
        msg.contains('token') ||
        msg.contains('expired') ||
        msg.contains('signature') ||
        msg.contains('unauthorized') ||
        msg.contains('权限') ||
        msg.contains('请先登录') ||
        msg.contains('未登录') ||
        msg.contains('guest user is disabled');
  }

  /// 登录获取 Token
  Future<String> login({
    required String serverUrl,
    required String username,
    required String password,
  }) async {
    final cleanUrl = _normalizeUrl(serverUrl);
    try {
      final response = await _dio.post(
        '$cleanUrl/api/auth/login',
        data: {
          'username': username,
          'password': password,
        },
        options: Options(
          receiveTimeout: const Duration(seconds: 6),
          sendTimeout: const Duration(seconds: 6),
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        final code = response.data['code'];
        if (code == 200) {
          final token = response.data['data']?['token'];
          if (token != null) return token.toString();
        }
        final message = response.data['message']?.toString() ?? '登录失败，请检查账号密码';
        throw Exception(message);
      }
      throw Exception('网络请求异常 (${response.statusCode})');
    } on DioException catch (e) {
      if (e.response?.data != null && e.response?.data is Map) {
        final msg = e.response?.data['message']?.toString();
        if (msg != null && msg.isNotEmpty) {
          throw Exception(msg);
        }
      }
      final code = e.response?.statusCode;
      if (code == 403) {
        throw Exception(
          '服务器拒绝访问 (HTTP 403)：可能是远程站点开启了 WAF/Cloudflare 防护、禁止了密码登录接口，或填入的是 WebDAV 地址而非 AList 地址',
        );
      }
      if (code == 404 || code == 405) {
        throw Exception(
          '登录接口不存在 (HTTP $code)：请检查服务器地址是否为 AList / OpenList 根地址（若为 WebDAV 请在「引擎与挂载」中添加）',
        );
      }
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        throw Exception('连接 OpenList 服务超时，请确认服务已启动或网络可达');
      }
      throw Exception('连接服务失败 (${code ?? e.type.name})');
    }
  }

  /// 校验已有 Token 是否依然有效（调用 /api/me，不耗费登录重试次数，绝不触发风控封禁）
  Future<bool> checkTokenValid({required DriveAccount account}) async {
    if (account.token.isEmpty) return false;
    final cleanUrl = _normalizeUrl(account.serverUrl);

    try {
      final response = await _dio.get(
        '$cleanUrl/api/me',
        options: Options(
          headers: {'Authorization': account.token},
          receiveTimeout: const Duration(seconds: 4),
          sendTimeout: const Duration(seconds: 4),
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        return response.data['code'] == 200;
      }
    } catch (_) {}
    return false;
  }

  /// 获取指定路径下的文件列表
  Future<List<DriveFile>> listFiles({
    required DriveAccount account,
    String path = '/',
    int page = 1,
    int perPage = 200,
    bool refresh = false,
  }) async {
    final cleanUrl = _normalizeUrl(account.serverUrl);

    try {
      final response = await _dio.post(
        '$cleanUrl/api/fs/list',
        data: {
          'path': path,
          'password': '',
          'page': page,
          'per_page': perPage,
          'refresh': refresh,
        },
        options: Options(
          headers: {
            if (account.token.isNotEmpty) 'Authorization': account.token,
          },
          receiveTimeout: const Duration(seconds: 35),
          sendTimeout: const Duration(seconds: 10),
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        final code = response.data['code'];
        if (code == 200) {
          final content = response.data['data']?['content'] as List?;
          if (content != null) {
            return content
                .map((item) =>
                    DriveFile.fromAlistJson(item as Map<String, dynamic>, path))
                .toList();
          }
          return [];
        }
        final msg = response.data['message']?.toString() ?? '获取目录失败';
        throw Exception(msg);
      }
      throw Exception('响应异常 (${response.statusCode})');
    } on DioException catch (e) {
      if (e.response?.data != null && e.response?.data is Map) {
        final msg = e.response?.data['message']?.toString();
        if (msg != null && msg.isNotEmpty) {
          throw Exception(msg);
        }
      }
      rethrow;
    }
  }

  /// 新建文件夹 (/api/fs/mkdir)
  Future<void> makeDir({
    required DriveAccount account,
    required String path,
  }) async {
    final cleanUrl = _normalizeUrl(account.serverUrl);
    final response = await _dio.post(
      '$cleanUrl/api/fs/mkdir',
      data: {'path': path},
      options: Options(
        headers: {
          if (account.token.isNotEmpty) 'Authorization': account.token,
        },
      ),
    );
    _ensureApiSuccess(response, '新建文件夹失败');
  }

  /// 重命名文件或文件夹 (/api/fs/rename)
  Future<void> renameFile({
    required DriveAccount account,
    required String path,
    required String newName,
  }) async {
    final cleanUrl = _normalizeUrl(account.serverUrl);
    final response = await _dio.post(
      '$cleanUrl/api/fs/rename',
      data: {
        'path': path,
        'name': newName,
      },
      options: Options(
        headers: {
          if (account.token.isNotEmpty) 'Authorization': account.token,
        },
      ),
    );
    _ensureApiSuccess(response, '重命名失败');
  }

  /// 删除文件或文件夹 (/api/fs/remove)
  Future<void> removeFiles({
    required DriveAccount account,
    required String dir,
    required List<String> names,
  }) async {
    final cleanUrl = _normalizeUrl(account.serverUrl);
    final response = await _dio.post(
      '$cleanUrl/api/fs/remove',
      data: {
        'dir': dir,
        'names': names,
      },
      options: Options(
        headers: {
          if (account.token.isNotEmpty) 'Authorization': account.token,
        },
      ),
    );
    _ensureApiSuccess(response, '删除失败');
  }

  /// 移动文件或文件夹 (/api/fs/move)
  Future<void> moveFiles({
    required DriveAccount account,
    required String srcDir,
    required String dstDir,
    required List<String> names,
  }) async {
    final cleanUrl = _normalizeUrl(account.serverUrl);
    final response = await _dio.post(
      '$cleanUrl/api/fs/move',
      data: {
        'src_dir': srcDir,
        'dst_dir': dstDir,
        'names': names,
      },
      options: Options(
        headers: {
          if (account.token.isNotEmpty) 'Authorization': account.token,
        },
      ),
    );
    _ensureApiSuccess(response, '移动文件失败');
  }

  /// 复制文件或文件夹，支持跨不同挂载网盘存储互传 (/api/fs/copy)
  Future<void> copyFiles({
    required DriveAccount account,
    required String srcDir,
    required String dstDir,
    required List<String> names,
  }) async {
    final cleanUrl = _normalizeUrl(account.serverUrl);
    final response = await _dio.post(
      '$cleanUrl/api/fs/copy',
      data: {
        'src_dir': srcDir,
        'dst_dir': dstDir,
        'names': names,
      },
      options: Options(
        headers: {
          if (account.token.isNotEmpty) 'Authorization': account.token,
        },
      ),
    );
    _ensureApiSuccess(response, '跨盘复制任务创建失败');
  }

  /// 流式上传本地文件到当前网盘目录 (/api/fs/put)
  Future<void> uploadFile({
    required DriveAccount account,
    required String localFilePath,
    required String remoteTargetPath,
    ProgressCallback? onSendProgress,
  }) async {
    final cleanUrl = _normalizeUrl(account.serverUrl);
    final file = File(localFilePath);
    if (!await file.exists()) {
      throw Exception('要上传的本地文件不存在');
    }
    final length = await file.length();

    final response = await _dio.put(
      '$cleanUrl/api/fs/put',
      data: file.openRead(),
      onSendProgress: onSendProgress,
      options: Options(
        headers: {
          if (account.token.isNotEmpty) 'Authorization': account.token,
          'File-Path': Uri.encodeComponent(remoteTargetPath),
          'Content-Type': 'application/octet-stream',
          'Content-Length': length,
        },
        sendTimeout: const Duration(minutes: 30),
        receiveTimeout: const Duration(minutes: 5),
      ),
    );
    _ensureApiSuccess(response, '上传文件失败');
  }

  /// 获取管理员后台配置的存储列表（需要管理员 Token）
  Future<List<Map<String, dynamic>>> getStorageList({
    required DriveAccount account,
  }) async {
    if (account.token.isEmpty) return [];
    final cleanUrl = _normalizeUrl(account.serverUrl);

    try {
      final response = await _dio.get(
        '$cleanUrl/api/admin/storage/list',
        options: Options(
          headers: {
            'Authorization': account.token,
          },
          receiveTimeout: const Duration(seconds: 5),
          sendTimeout: const Duration(seconds: 5),
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        final code = response.data['code'];
        if (code == 200) {
          final content = response.data['data']?['content'] as List?;
          if (content != null) {
            return content.cast<Map<String, dynamic>>();
          }
        }
      }
    } catch (_) {}
    return [];
  }

  /// 一键在本地 OpenList 后台创建本机存储驱动 (/api/admin/storage/create)
  Future<void> createLocalStorageMount({
    required DriveAccount account,
    required String mountPath,
    required String localRootPath,
    String remark = '手机内部存储',
  }) async {
    if (account.token.isEmpty) {
      throw Exception('请先同步或登录管理员 Token');
    }
    final cleanUrl = _normalizeUrl(account.serverUrl);
    final cleanMount = mountPath.startsWith('/') ? mountPath : '/$mountPath';

    final additionMap = {
      'root_folder_path': localRootPath,
      'thumbnail': false,
      'thumb_cache_folder': '',
      'show_hidden': false,
      'mkdir_perm': '777',
      'recycle_bin_path': 'delete permanently',
    };

    final response = await _dio.post(
      '$cleanUrl/api/admin/storage/create',
      data: {
        'mount_path': cleanMount,
        'order': 0,
        'remark': remark,
        'cache_expiration': 30,
        'web_proxy': false,
        'webdav_policy': 'native_proxy',
        'down_proxy_url': '',
        'extract_folder': '',
        'driver': 'Local',
        'addition': jsonEncode(additionMap),
      },
      options: Options(
        headers: {
          'Authorization': account.token,
        },
      ),
    );
    _ensureApiSuccess(response, '挂载本地目录失败');
  }

  /// 一键在本地 OpenList 后台创建 WebDAV 存储驱动
  Future<void> createWebDavStorageMount({
    required DriveAccount account,
    required String mountPath,
    required String address,
    required String username,
    required String password,
    String rootFolderPath = '/',
    String remark = 'WebDAV 存储',
  }) async {
    if (account.token.isEmpty) {
      throw Exception('请先同步或登录管理员 Token');
    }
    final cleanUrl = _normalizeUrl(account.serverUrl);
    final cleanMount = mountPath.startsWith('/') ? mountPath : '/$mountPath';

    final additionMap = {
      'vendor': 'other',
      'address': address.trim(),
      'username': username.trim(),
      'password': password,
      'root_folder_path':
          rootFolderPath.trim().isEmpty ? '/' : rootFolderPath.trim(),
    };

    final response = await _dio.post(
      '$cleanUrl/api/admin/storage/create',
      data: {
        'mount_path': cleanMount,
        'order': 0,
        'remark': remark,
        'cache_expiration': 30,
        'web_proxy': false,
        'webdav_policy': 'native_proxy',
        'down_proxy_url': '',
        'extract_folder': '',
        'driver': 'WebDav',
        'addition': jsonEncode(additionMap),
      },
      options: Options(
        headers: {
          'Authorization': account.token,
        },
      ),
    );
    _ensureApiSuccess(response, '挂载 WebDAV 失败');
  }

  /// 删除已挂载的存储驱动 (/api/admin/storage/delete)
  Future<void> deleteStorageMount({
    required DriveAccount account,
    required int storageId,
  }) async {
    final cleanUrl = _normalizeUrl(account.serverUrl);
    final response = await _dio.post(
      '$cleanUrl/api/admin/storage/delete',
      queryParameters: {'id': storageId},
      options: Options(
        headers: {
          'Authorization': account.token,
        },
      ),
    );
    _ensureApiSuccess(response, '移除挂载失败');
  }

  /// 获取文件详情与直链
  Future<String?> getDownloadUrl({
    required DriveAccount account,
    required String filePath,
  }) async {
    final cleanUrl = _normalizeUrl(account.serverUrl);

    try {
      final response = await _dio.post(
        '$cleanUrl/api/fs/get',
        data: {
          'path': filePath,
          'password': '',
        },
        options: Options(
          headers: {
            if (account.token.isNotEmpty) 'Authorization': account.token,
          },
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        final code = response.data['code'];
        if (code == 200) {
          final raw = response.data['data']?['raw_url'] as String?;
          if (raw != null && raw.isNotEmpty) return raw;
        } else if (code == 401 || code == 403) {
          throw Exception(response.data['message']?.toString() ?? '401 Token 已过期');
        }
      }
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        throw Exception('401 Token 已过期');
      }
    } catch (e) {
      if (isAuthError(e)) rethrow;
    }

    // 兜底构建 /d/ 直链
    final encodedPath =
        filePath.split('/').map((seg) => Uri.encodeComponent(seg)).join('/');
    return '$cleanUrl/d$encodedPath';
  }

  /// 在线拉取文本/代码文件原始字节流（支持大文件 Range 截断与压缩头控制）
  Future<Uint8List> fetchTextBytes({
    required String url,
    int fileSize = 0,
  }) async {
    final headers = <String, dynamic>{
      'Accept-Encoding': 'gzip, deflate, identity',
    };
    // 仅在已知文件超过 512KB 时才启用 Range 请求，避免空文件 (0B) 或小文件触发 416 Range Not Satisfiable
    if (fileSize > 524288) {
      headers['Range'] = 'bytes=0-524287';
    }

    final response = await _dio.get<List<int>>(
      url,
      options: Options(
        responseType: ResponseType.bytes,
        receiveTimeout: const Duration(seconds: 15),
        headers: headers,
        validateStatus: (status) => status != null && status < 400,
      ),
    );
    final bytes = response.data ?? const <int>[];
    return Uint8List.fromList(bytes);
  }

  /// 在线拉取文本/代码文件内容用于预览（自动识别 UTF-8 / GBK / UTF-16）
  Future<String> fetchTextContent({required String url, int fileSize = 0}) async {
    final bytes = await fetchTextBytes(url: url, fileSize: fileSize);
    final res = await OpenListManager.decodeTextBytes(bytes);
    return res.text;
  }

  /// 全局或按目录搜索文件 (/api/fs/search)
  Future<List<DriveFile>> searchFiles({
    required DriveAccount account,
    required String keywords,
    String parent = '/',
    int scope = 0,
    int page = 1,
    int perPage = 50,
  }) async {
    final cleanUrl = _normalizeUrl(account.serverUrl);
    try {
      final response = await _dio.post(
        '$cleanUrl/api/fs/search',
        data: {
          'parent': parent,
          'keywords': keywords,
          'scope': scope,
          'page': page,
          'per_page': perPage,
        },
        options: Options(
          headers: {
            if (account.token.isNotEmpty) 'Authorization': account.token,
          },
          receiveTimeout: const Duration(seconds: 15),
          sendTimeout: const Duration(seconds: 10),
        ),
      );

      if (response.statusCode == 200 && response.data != null) {
        final code = response.data['code'];
        if (code == 200) {
          final content = response.data['data']?['content'] as List?;
          if (content != null) {
            return content.map((item) {
              final map = item as Map<String, dynamic>;
              final itemParent = map['parent']?.toString();
              final resolvedParent =
                  (itemParent != null && itemParent.isNotEmpty)
                      ? itemParent
                      : parent;
              return DriveFile.fromAlistJson(map, resolvedParent);
            }).toList();
          }
          return [];
        }
        final msg = response.data['message']?.toString() ?? '搜索失败，请确认后台已开启搜索索引';
        throw Exception(msg);
      }
      throw Exception('搜索请求异常 (${response.statusCode})');
    } on DioException catch (e) {
      if (e.response?.data is Map) {
        final msg = e.response?.data['message']?.toString();
        if (msg != null && msg.isNotEmpty) {
          throw Exception(msg);
        }
      }
      rethrow;
    }
  }

  void _ensureApiSuccess(Response response, String fallbackError) {
    if (response.statusCode == 200 && response.data is Map) {
      final code = response.data['code'];
      if (code == 200) return;
      final msg = response.data['message']?.toString();
      throw Exception(msg != null && msg.isNotEmpty ? msg : fallbackError);
    }
    throw Exception('$fallbackError (${response.statusCode})');
  }

  String _normalizeUrl(String url) {
    String trimmed = url.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'http://$trimmed';
    }
    // 自动剥离用户可能误粘贴的后台路径后缀（如 /@manage、/@login）
    final manageIdx = trimmed.indexOf('/@');
    if (manageIdx != -1) {
      trimmed = trimmed.substring(0, manageIdx);
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }
}

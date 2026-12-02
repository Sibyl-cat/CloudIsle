import 'package:flutter/material.dart';
import '../../data/models/drive_account.dart';
import '../../data/services/alist_service.dart';

class AddAccountDialog extends StatefulWidget {
  final DriveAccount? initialAccount;

  const AddAccountDialog({super.key, this.initialAccount});

  @override
  State<AddAccountDialog> createState() => _AddAccountDialogState();
}

class _AddAccountDialogState extends State<AddAccountDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _urlController;
  late TextEditingController _usernameController;
  late TextEditingController _passwordController;
  late TextEditingController _tokenController;

  bool _isLoading = false;
  bool _showManualToken = false;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    final a = widget.initialAccount;
    _nameController = TextEditingController(text: a?.name ?? '我的远程网盘');
    _urlController = TextEditingController(text: a?.serverUrl ?? '');
    _usernameController = TextEditingController(text: a?.username ?? '');
    _passwordController = TextEditingController(text: a?.password ?? '');
    _tokenController = TextEditingController(text: a?.token ?? '');
    if (a != null && a.token.isNotEmpty && a.password.isEmpty) {
      _showManualToken = true;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _submit({bool skipLogin = false}) async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
      _errorMsg = null;
    });

    final serverUrl = _urlController.text.trim();
    final username = _usernameController.text.trim();
    final password = _passwordController.text.trim();
    String token = _tokenController.text.trim();

    // 只要填写了用户名和密码（且未手动强制指定新 Token、未选择跳过登录），调用 login 获取最新有效 Token
    if (!skipLogin &&
        username.isNotEmpty &&
        password.isNotEmpty &&
        !_showManualToken) {
      try {
        final service = AlistService();
        token = await service.login(
          serverUrl: serverUrl,
          username: username,
          password: password,
        );
      } catch (e) {
        setState(() {
          _isLoading = false;
          _errorMsg =
              '登录获取 Token 失败: ${e.toString().replaceAll("Exception: ", "")}';
        });
        return;
      }
    }

    final newAccount = DriveAccount(
      id: widget.initialAccount?.id ??
          DateTime.now().millisecondsSinceEpoch.toString(),
      name: _nameController.text.trim(),
      serverUrl: serverUrl,
      username: username,
      password: password,
      token: token,
      driveType: 'alist',
    );

    if (mounted) {
      Navigator.of(context).pop(newAccount);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return AlertDialog(
      title: Row(
        children: [
          Icon(Icons.cloud_sync_rounded, color: colorScheme.primary),
          const SizedBox(width: 10),
          Text(widget.initialAccount == null ? '添加远程 OpenList / AList' : '编辑远程网盘配置'),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '填入账号与密码后，当远程 Token 过期（默认 48 小时）时，App 将在后台自动重登续期，永不断连：',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: '网盘名称',
                  hintText: '如：家里 NAS / 云端 OpenList',
                  prefixIcon: Icon(Icons.drive_file_rename_outline_rounded),
                ),
                validator: (v) => v == null || v.isEmpty ? '请输入名称' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _urlController,
                decoration: const InputDecoration(
                  labelText: '服务器地址 (URL)',
                  hintText: '如：https://pan.mydomain.com:5244',
                  prefixIcon: Icon(Icons.link_rounded),
                ),
                validator: (v) {
                  if (v == null || v.isEmpty) return '请输入服务器地址';
                  if (!v.startsWith('http://') && !v.startsWith('https://')) {
                    return '须以 http:// 或 https:// 开头';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _usernameController,
                decoration: const InputDecoration(
                  labelText: '用户名 (选填，公开网盘可留空)',
                  prefixIcon: Icon(Icons.person_outline_rounded),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _passwordController,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: '密码 (保存后支持 Token 过期自动续期)',
                  prefixIcon: Icon(Icons.lock_outline_rounded),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: Icon(
                    _showManualToken
                        ? Icons.expand_less_rounded
                        : Icons.key_rounded,
                    size: 16,
                  ),
                  label: Text(
                    _showManualToken ? '收起手动 Token' : '使用手动 Token (2FA/API令牌)',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () {
                    setState(() => _showManualToken = !_showManualToken);
                  },
                ),
              ),
              if (_showManualToken) ...[
                const SizedBox(height: 4),
                TextFormField(
                  controller: _tokenController,
                  decoration: const InputDecoration(
                    labelText: '访问令牌 (Authorization Token)',
                    hintText: '粘贴永久令牌或网页抓取的 Token',
                    prefixIcon: Icon(Icons.vpn_key_rounded),
                  ),
                ),
              ],
              if (_errorMsg != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMsg!,
                  style: TextStyle(color: colorScheme.error, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _isLoading ? null : () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        if (_errorMsg != null)
          TextButton(
            onPressed: _isLoading ? null : () => _submit(skipLogin: true),
            child: const Text('跳过登录直接保存'),
          ),
        FilledButton(
          onPressed: _isLoading ? null : () => _submit(),
          child: _isLoading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('保存并刷新连接'),
        ),
      ],
    );
  }
}

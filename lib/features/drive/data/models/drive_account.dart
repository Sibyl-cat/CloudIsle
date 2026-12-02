class DriveAccount {
  final String id;
  final String name;
  final String serverUrl;
  final String username;
  final String password;
  final String token;
  final String driveType; // 'alist', 'webdav', 'demo'
  final bool isDefault;

  const DriveAccount({
    required this.id,
    required this.name,
    required this.serverUrl,
    this.username = '',
    this.password = '',
    this.token = '',
    this.driveType = 'alist',
    this.isDefault = false,
  });

  DriveAccount copyWith({
    String? id,
    String? name,
    String? serverUrl,
    String? username,
    String? password,
    String? token,
    String? driveType,
    bool? isDefault,
  }) {
    return DriveAccount(
      id: id ?? this.id,
      name: name ?? this.name,
      serverUrl: serverUrl ?? this.serverUrl,
      username: username ?? this.username,
      password: password ?? this.password,
      token: token ?? this.token,
      driveType: driveType ?? this.driveType,
      isDefault: isDefault ?? this.isDefault,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'serverUrl': serverUrl,
        'username': username,
        'password': password,
        'token': token,
        'driveType': driveType,
        'isDefault': isDefault,
      };

  factory DriveAccount.fromJson(Map<String, dynamic> json) => DriveAccount(
        id: json['id'] as String? ?? 'default',
        name: json['name'] as String? ?? '网盘账号',
        serverUrl: json['serverUrl'] as String? ?? '',
        username: json['username'] as String? ?? '',
        password: json['password'] as String? ?? '',
        token: json['token'] as String? ?? '',
        driveType: json['driveType'] as String? ?? 'alist',
        isDefault: json['isDefault'] as bool? ?? false,
      );

  static const DriveAccount localOpenList = DriveAccount(
    id: 'local_openlist',
    name: '本地内置 OpenList (手机本地)',
    serverUrl: 'http://127.0.0.1:5244',
    driveType: 'alist',
    isDefault: true,
  );
}

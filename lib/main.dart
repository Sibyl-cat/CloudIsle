import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'core/download/download_manager.dart';
import 'core/services/openlist_manager.dart';
import 'theme/app_theme.dart';
import 'features/navigation/presentation/pages/main_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // 初始化全局下载引擎
  await DownloadManager.instance.initialize();

  // 预启动手机本地内置 OpenList 核心引擎
  OpenListManager.startServer().catchError((_) => const OpenListStatus(isRunning: false));

  runApp(
    const ProviderScope(
      child: CloudIsleApp(),
    ),
  );
}

class CloudIsleApp extends StatelessWidget {
  const CloudIsleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CloudIsle',
      debugShowCheckedModeBanner: false,
      
      // MD3 主题配置
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: ThemeMode.system, // 响应系统暗黑模式

      home: const MainScreen(),
    );
  }
}

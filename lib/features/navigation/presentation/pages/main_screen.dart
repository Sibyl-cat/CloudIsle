import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/download/download_provider.dart';
import '../../../../core/mcp/mcp_service.dart';
import '../../../drive/presentation/pages/drive_page.dart';
import '../../../drive/presentation/pages/openlist_console_page.dart';
import '../../../drive/presentation/providers/drive_provider.dart';
import '../../../transfer/presentation/pages/transfer_page.dart';
import '../providers/navigation_provider.dart';

class MainScreen extends ConsumerStatefulWidget {
  const MainScreen({super.key});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen> {
  DateTime? _lastBackPressTime;

  @override
  void initState() {
    super.initState();
    // 伴随主屏启动自动装载并启动 MCP 服务端
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(mcpProvider);
    });
  }

  final List<Widget> _pages = const [
    DrivePage(),
    TransferPage(),
    OpenListConsolePage(),
  ];

  void _handleBackPress() {
    final currentIndex = ref.read(navigationIndexProvider);

    // 如果不在云盘首页，优先切换回云盘首页
    if (currentIndex != 0) {
      ref.read(navigationIndexProvider.notifier).state = 0;
      return;
    }

    // 如果在云盘深层目录，优先返回上一级目录
    final driveNotifier = ref.read(driveProvider.notifier);
    if (driveNotifier.canGoBack()) {
      driveNotifier.goBack();
      return;
    }

    // 如果已经在根目录，双击返回键退出应用
    final now = DateTime.now();
    if (_lastBackPressTime == null ||
        now.difference(_lastBackPressTime!) > const Duration(seconds: 2)) {
      _lastBackPressTime = now;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('再按一次返回键退出 CloudIsle'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    SystemNavigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = ref.watch(navigationIndexProvider);
    final activeCount = ref.watch(downloadManagerProvider).activeTasks.length;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBackPress();
      },
      child: Scaffold(
        body: IndexedStack(
          index: currentIndex,
          children: _pages,
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: currentIndex,
          onDestinationSelected: (index) {
            ref.read(navigationIndexProvider.notifier).state = index;
          },
          destinations: [
            const NavigationDestination(
              icon: Icon(Icons.cloud_outlined),
              selectedIcon: Icon(Icons.cloud_rounded),
              label: '云盘',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: activeCount > 0,
                label: Text('$activeCount'),
                child: const Icon(Icons.swap_vert_outlined),
              ),
              selectedIcon: Badge(
                isLabelVisible: activeCount > 0,
                label: Text('$activeCount'),
                child: const Icon(Icons.swap_vert_rounded),
              ),
              label: '传输中心',
            ),
            const NavigationDestination(
              icon: Icon(Icons.dns_outlined),
              selectedIcon: Icon(Icons.dns_rounded),
              label: '引擎与挂载',
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'download_manager.dart';

final downloadManagerProvider = ChangeNotifierProvider<DownloadManager>((ref) {
  return DownloadManager.instance;
});

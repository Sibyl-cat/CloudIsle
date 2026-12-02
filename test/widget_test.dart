import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cloudisle/main.dart';

void main() {
  testWidgets('CloudIsle main navigation smoke test',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: CloudIsleApp(),
      ),
    );

    expect(find.text('云盘'), findsOneWidget);
    expect(find.text('传输中心'), findsOneWidget);
    expect(find.text('引擎与挂载'), findsOneWidget);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:syncwave/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Start offline, navigate to the library and inspect this phone', (
    tester,
  ) async {
    app.main();
    Future<void> waitFor(Finder target) async {
      for (int i = 0; i < 150 && target.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(target, findsWidgets);
    }

    Future<void> open(String label) async {
      final target = find.text(label).first;
      await waitFor(target);
      await tester.ensureVisible(target);
      await tester.pumpAndSettleForNavigation();
      await tester.tap(target);
      await tester.pumpAndSettleForNavigation();
    }

    for (int i = 0; i < 150; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('Create Party').evaluate().isNotEmpty) break;
      if (find.text('Get started').evaluate().isNotEmpty) {
        await open('Get started');
        await open('Continue');
        break;
      }
    }
    await waitFor(find.text('Create Party'));
    await open('Library');
    await waitFor(find.text('Add local music'));
    await open('Settings');
    await waitFor(find.text('Audio calibration'));
    await open('Audio calibration');
    await waitFor(find.text('Manual delay'));
    expect(tester.takeException(), isNull);
  });
}

// The welcome artwork animates continuously and device status refreshes
// periodically, so an unbounded pumpAndSettle would be unreliable here.
extension on WidgetTester {
  Future<void> pumpAndSettleForNavigation() async {
    await pump();
    await pump(const Duration(milliseconds: 500));
    await pump();
  }
}

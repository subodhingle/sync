import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:syncwave/config/theme.dart';
import 'package:syncwave/features/diagnostics/diagnostics.dart';
import 'package:syncwave/features/devices/devices.dart';
import 'package:syncwave/features/home/home.dart';
import 'package:syncwave/features/session/session.dart';
import 'package:syncwave/main.dart' show SyncWave;
import 'package:syncwave/providers/app.dart';
import 'package:syncwave/widgets/parts.dart';
import 'package:syncwave/widgets/sliders.dart';

/// Presentation-only test double. An unexpected service call fails this test.
class _LocalState extends ChangeNotifier implements AppState {
  @override
  bool loaded = false;
  @override
  bool onboarded = false;
  @override
  ThemeMode get theme => ThemeMode.dark;
  @override
  String get error => '';
  @override
  Track? get current => null;
  @override
  List<Peer> get pending => [];
  void startup() {
    loaded = true;
    notifyListeners();
  }

  @override
  Future<void> onboard() async {
    onboarded = true;
    notifyListeners();
  }

  @override
  bool get inSession => false;
  @override
  bool get playing => false;
  @override
  bool get isHost => false;
  @override
  bool get busy => false;
  @override
  String get bluetoothStatus => 'Permission denied';
  @override
  String get wifiStatus => 'Offline';
  @override
  List<Peer> get peers => [];
  @override
  List<String> get history => [];
  @override
  List<Track> get library => [];
  @override
  Future<void> importMusic() => throw StateError('Unexpected picker request');
  @override
  String route = 'Speaker';
  @override
  int get latencyUs => 25000;
  @override
  int delayMs = 999;
  @override
  Future<void> setDelay(int ms) async {
    delayMs = ms;
  }

  @override
  Map<String, int> get suggestions => {};
  @override
  int? get suggestionMs => null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ApprovalState extends _LocalState {
  @override
  bool get inSession => true;
  @override
  bool get isHost => true;
  @override
  bool get locked => false;
  @override
  bool get syncing => true;
  @override
  String get sessionName => 'Test group';
  @override
  String get mode => 'ble';
  @override
  String get phase => 'Waiting for approval';
  @override
  String get pin => '123456';
  @override
  double get master => 1;
  @override
  List<Peer> get pending => [Peer('peer-id', 'Test speaker', 'Android', 'BLE')];
  @override
  String? check(String key) => key == 'peer-id' ? 'VE-39' : null;
  (String, bool)? decision;
  @override
  Future<void> approve(String key, bool allow) async {
    decision = (key, allow);
  }
}

Widget _screen(Widget child, {Brightness mode = Brightness.dark}) =>
    MaterialApp(
      theme: waveTheme(mode),
      home: Scaffold(body: child),
    );

void main() {
  testWidgets('Startup waits for state and allows offline onboarding', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = _LocalState();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appProvider.overrideWith((ref) => state)],
        child: const SyncWave(),
      ),
    );
    expect(find.text('SyncWave'), findsOneWidget);
    state.startup();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final begin = find.text('Get started');
    await tester.ensureVisible(begin);
    await tester.pump();
    await tester.tap(begin);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final next = find.text('Continue');
    for (var i = 0; i < 10 && next.hitTestable().evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(next.hitTestable(), findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Create Party'), findsOneWidget);
    expect(find.text('Join Party'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test('Clock rendering clamps negatives and handles long recordings', () {
    expect(clockText(-1), '00:00');
    expect(clockText(60000000), '01:00');
    expect(clockText(3700000000), '1:01:40');
  });

  testWidgets(
    'Network mode remains available when Bluetooth access is denied',
    (tester) async {
      final state = _LocalState();
      await tester.pumpWidget(_screen(Dashboard(state)));
      expect(find.text('Permission denied'), findsOneWidget);
      expect(find.text('Create Party'), findsOneWidget);
      expect(find.text('Join Party'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
      await tester.pumpWidget(
        _screen(CreateParty(state), mode: Brightness.light),
      );
      await tester.tap(find.text('Local network'));
      await tester.pumpAndSettle();
      final selected = find.widgetWithText(ListTile, 'Local network');
      expect(
        find.descendant(
          of: selected,
          matching: find.byIcon(Icons.check_circle),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'A pending device requires a deliberate approval after comparing codes',
    (tester) async {
      final state = _ApprovalState();
      await tester.pumpWidget(_screen(Devices(state)));
      expect(find.text('VE-39'), findsOneWidget);
      expect(find.text('Test speaker'), findsOneWidget);
      expect(state.decision, isNull);
      await tester.tap(find.text('Reject'));
      expect(state.decision, ('peer-id', false));
    },
  );

  testWidgets('Route updates and adjustment buttons clamp at 1000 ms', (
    tester,
  ) async {
    final state = _LocalState();
    await tester.pumpWidget(_screen(Calibration(state)));
    expect(find.text('Speaker'), findsOneWidget);
    await tester.tap(find.text('+10'));
    expect(state.delayMs, 1000);
    state.route = 'Headphones';
    await tester.pumpWidget(_screen(Calibration(state)));
    expect(find.text('Headphones'), findsOneWidget);
    expect(find.text('+1'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '+1'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('-1'));
    expect(state.delayMs, 999);
  });

  testWidgets('Seeking sends one command when the slider is released', (
    tester,
  ) async {
    final commits = <double>[];
    await tester.pumpWidget(
      _screen(CommitSlider(value: .5, onCommit: commits.add)),
    );
    final slider = find.byType(Slider);
    final gesture = await tester.startGesture(tester.getCenter(slider));
    await gesture.moveBy(const Offset(50, 0));
    await gesture.moveBy(const Offset(40, 0));
    expect(commits, isEmpty);
    await gesture.up();
    expect(commits, hasLength(1));
    expect(commits.single, greaterThan(.5));
    await tester.pumpAndSettle();
  });
}

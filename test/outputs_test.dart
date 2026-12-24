import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:syncwave/features/devices/outputs.dart';
import 'package:syncwave/providers/app.dart';
import 'package:syncwave/services/audio/outputs.dart';

class _Local extends ChangeNotifier implements AppState {
  @override
  bool playing = false;
  @override
  bool get busy => false;
  @override
  bool get inSession => false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> outputs({
  List<String> ids = const ['7', '11'],
  List<String> active = const [],
  List<String> selected = const [],
  bool direct = true,
}) => {
  'direct': direct,
  'systemPicker': true,
  'selected': selected,
  'outputs': [
    for (final id in ids)
      {
        'id': id,
        'name': 'Speaker $id',
        'kind': 'bluetooth',
        'active': active.contains(id),
        'selectable': direct,
      },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('paired, selected and actively routed are distinct', () {
    const ids = ['7', '11'];
    final data = OutputSnapshot.parse(
      outputs(ids: ['7', '11', '11'], selected: ids, active: ['11']),
    );
    expect(data.groupActive, isFalse);
    expect(data.outputs, hasLength(2));
    expect(data.candidates, {'7', '11'});
    expect(
      OutputSnapshot.parse(outputs(active: ids, selected: ids)).groupActive,
      isTrue,
    );
    expect(
      OutputSnapshot.parse(outputs(ids: ['7'], active: ids, selected: ids))
          .groupActive,
      isFalse,
    );
    expect(OutputSnapshot.parse(outputs(direct: false)).candidates, isEmpty);
  });

  test('invalid direct group sizes never reach the platform', () async {
    const service = SpeakerRoutes();
    for (final ids in [
      {'7'},
      {'7', ''},
      {'1', '2', '3', '4', '5'},
    ]) {
      await expectLater(service.configure(ids), throwsArgumentError);
    }
  });

  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Map<String, dynamic> current;
  late List<MethodCall> calls;
  late _Local app;
  bool reject = false;
  setUp(() {
    calls = [];
    app = _Local();
    reject = false;
    current = outputs();
    messenger.setMockMethodCallHandler(SpeakerRoutes.channel, (call) async {
      calls.add(call);
      if (call.method == 'pick' || call.method == 'pair') return true;
      if (call.method == 'configure') {
        if (reject)
          throw PlatformException(
            code: 'outputs',
            message: 'Use system audio sharing.',
          );
        final selected = List<String>.from(call.arguments['ids'] as List);
        current = outputs(selected: selected);
      }
      return current;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(SpeakerRoutes.channel, null);
    app.dispose();
  });

  Future<void> show(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 1160);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: BluetoothSpeakers(app))),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label);
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'two routes require explicit selection, hardware confirmation and reset',
    (tester) async {
      await show(tester);
      await tap(tester, 'Pair speakers');
      await tap(tester, 'Media output');
      expect(calls.map((e) => e.method), containsAllInOrder(['pair', 'pick']));
      await tap(tester, 'Speaker 7');
      await tap(tester, 'Use selected speakers');
      expect(calls.any((c) => c.method == 'configure'), isFalse);
      await tap(tester, 'Speaker 11');
      await tap(tester, 'Use selected speakers');
      expect(calls.last.arguments['ids'], ['7', '11']);
      expect(find.text('2 speakers selected'), findsOneWidget);
      expect(find.text('2 speakers routed'), findsNothing);
      current = outputs(active: ['7', '11'], selected: ['7', '11']);
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(find.text('2 speakers routed'), findsOneWidget);
      await tap(tester, 'Use system audio');
      expect(calls.last.arguments['ids'], isEmpty);
      expect(find.text('Use system audio'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a rejected group is never reported as routed', (tester) async {
    reject = true;
    await show(tester);
    await tap(tester, 'Speaker 7');
    await tap(tester, 'Speaker 11');
    await tap(tester, 'Use selected speakers');
    expect(find.text('Use system audio sharing.'), findsOneWidget);
    expect(find.text('2 speakers routed'), findsNothing);
    expect(find.text('Use system audio'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('lost output can be cleared only after playback stops', (
    tester,
  ) async {
    app.playing = true;
    current = outputs(ids: ['7'], selected: ['7', '11']);
    await show(tester);
    await tap(tester, 'Use system audio');
    expect(calls.any((c) => c.method == 'configure'), isFalse);
    app.playing = false;
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    await tap(tester, 'Use system audio');
    expect(calls.last.arguments['ids'], isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('iPhone exposes the system picker without direct selection', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      current = outputs(direct: false, ids: ['7'], active: ['7']);
      await show(tester);
      expect(find.text('Pair speakers'), findsNothing);
      expect(find.byType(CheckboxListTile), findsNothing);
      await tap(tester, 'Choose audio output');
      expect(calls.last.method, 'pick');
      expect(find.text('Active audio route'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

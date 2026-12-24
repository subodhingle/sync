import 'package:flutter/services.dart';

class SpeakerOutput {
  const SpeakerOutput(
    this.id,
    this.name,
    this.kind,
    this.active,
    this.selectable,
  );

  final String id;
  final String name;
  final String kind;
  final bool active;
  final bool selectable;
}

/// A connected device is a candidate, not proof Android has routed audio to it.
class OutputSnapshot {
  const OutputSnapshot({
    this.outputs = const [],
    this.selected = const {},
    this.direct = false,
    this.systemPicker = false,
    this.message,
  });

  final List<SpeakerOutput> outputs;
  final Set<String> selected;
  final bool direct;
  final bool systemPicker;
  final String? message;

  Set<String> get candidates => {
    for (final output in outputs)
      if (direct && output.selectable && output.kind == 'bluetooth') output.id,
  };

  bool get groupActive =>
      selected.length >= 2 &&
      selected.every((id) => outputs.any((o) => o.id == id && o.active));

  factory OutputSnapshot.parse(Map<Object?, Object?> data) {
    final byId = <String, SpeakerOutput>{};
    for (final row in (data['outputs'] as List? ?? const [])) {
      if (row is! Map || row['id'] is! String) continue;
      final id = row['id'] as String;
      if (id.isEmpty) continue;
      final name = (row['name'] as String?)?.trim() ?? '';
      byId[id] = SpeakerOutput(
        id,
        name.isEmpty ? 'Audio output' : name,
        row['kind'] as String? ?? 'other',
        row['active'] == true,
        row['selectable'] == true,
      );
    }
    return OutputSnapshot(
      outputs: byId.values.toList(growable: false),
      selected: (data['selected'] as List? ?? const [])
          .whereType<String>()
          .toSet(),
      direct: data['direct'] == true,
      systemPicker: data['systemPicker'] == true,
      message: data['message'] as String?,
    );
  }
}

class SpeakerRoutes {
  const SpeakerRoutes();
  static const channel = MethodChannel('syncwave/outputs');

  Future<OutputSnapshot> _request(String method, [Object? args]) async {
    final data = await channel.invokeMapMethod<Object?, Object?>(method, args);
    if (data == null) throw StateError('No audio output information.');
    return OutputSnapshot.parse(data);
  }

  Future<OutputSnapshot> list() => _request('list');
  Future<bool> open({bool pairing = false}) async =>
      await channel.invokeMethod<bool>(pairing ? 'pair' : 'pick') ?? false;

  Future<OutputSnapshot> configure(Set<String> ids) async {
    if (ids.length == 1 || ids.length > 4 || ids.contains('')) {
      throw ArgumentError(
        'Select two to four distinct outputs or use the system route.',
      );
    }
    return _request('configure', {'ids': ids.toList(growable: false)});
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';

import '../models/models.dart';

class Store extends GeneratedDatabase {
  Store(super.executor);
  static Future<(Store, String)> open() async {
    final root = (await getApplicationSupportDirectory()).path;
    return (
      Store(NativeDatabase.createInBackground(File('$root/syncwave.sqlite'))),
      root,
    );
  }

  @override
  int get schemaVersion => 1;
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {
      await customStatement(
        'CREATE TABLE settings (name TEXT PRIMARY KEY, value TEXT NOT NULL)',
      );
    },
  );
  Future<Json> read(String key) async {
    final rows = await customSelect(
      'SELECT value FROM settings WHERE name=?',
      variables: [Variable.withString(key)],
    ).get();
    return rows.isEmpty
        ? {}
        : jsonDecode(rows.first.read<String>('value')) as Json;
  }

  Future<void> write(String key, Json value) => customStatement(
    'INSERT OR REPLACE INTO settings(name,value) VALUES(?,?)',
    [key, jsonEncode(value)],
  );
}

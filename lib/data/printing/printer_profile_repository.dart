import 'package:drift/drift.dart';
import '../../data/database/studio_database.dart' show StudioDatabase;

class PrinterProfile {
  const PrinterProfile({required this.id, required this.displayName, required this.adapterType, required this.hardwareIdentifier, required this.paperSize, required this.cutMode, required this.isDefault, this.colorProfile, this.lastConnectedAt});
  final String id;
  final String displayName;
  final String adapterType;
  final String hardwareIdentifier;
  final String paperSize;
  final String cutMode;
  final bool isDefault;
  final String? colorProfile;
  final DateTime? lastConnectedAt;
}

class PrinterProfileRepository {
  PrinterProfileRepository(this._db);
  final StudioDatabase _db;

  Future<List<PrinterProfile>> list() async {
    final rows = await _db.customSelect('SELECT * FROM printer_settings ORDER BY is_default DESC, display_name COLLATE NOCASE ASC').get();
    return rows.map(_fromRow).toList(growable: false);
  }

  Future<void> save({required String id, required String displayName, required String adapterType, required String hardwareIdentifier, required String paperSize, required String cutMode, String? colorProfile, required bool makeDefault}) async {
    final name = displayName.trim();
    final identifier = hardwareIdentifier.trim();
    if (name.isEmpty || identifier.isEmpty) throw ArgumentError('Printer name and identifier are required.');
    if (!['4x6', '2x6'].contains(paperSize)) throw ArgumentError('Unsupported paper size.');
    if (!['standard', 'auto', 'manual'].contains(cutMode)) throw ArgumentError('Unsupported cut mode.');
    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    await _db.transaction(() async {
      if (makeDefault) await _db.customStatement('UPDATE printer_settings SET is_default = 0, updated_at = ? WHERE is_default = 1', [now]);
      await _db.customStatement('INSERT INTO printer_settings (id, display_name, adapter_type, hardware_identifier, paper_size, cut_mode, color_profile, is_default, last_connected_at, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, NULL, ?, ?) ON CONFLICT(id) DO UPDATE SET display_name = excluded.display_name, adapter_type = excluded.adapter_type, hardware_identifier = excluded.hardware_identifier, paper_size = excluded.paper_size, cut_mode = excluded.cut_mode, color_profile = excluded.color_profile, is_default = excluded.is_default, updated_at = excluded.updated_at', [id, name, adapterType, identifier, paperSize, cutMode, colorProfile, makeDefault ? 1 : 0, now, now]);
      if (!makeDefault) {
        final defaults = await _db.customSelect('SELECT id FROM printer_settings WHERE is_default = 1 LIMIT 1').get();
        if (defaults.isEmpty) await _db.customStatement('UPDATE printer_settings SET is_default = 1, updated_at = ? WHERE id = ?', [now, id]);
      }
    });
  }

  Future<void> setDefault(String id) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    await _db.transaction(() async {
      final rows = await _db.customSelect('SELECT id FROM printer_settings WHERE id = ? LIMIT 1', variables: [Variable.withString(id)]).get();
      if (rows.isEmpty) throw StateError('Printer profile no longer exists.');
      await _db.customStatement('UPDATE printer_settings SET is_default = 0, updated_at = ?', [now]);
      final changed = await _db.customUpdate('UPDATE printer_settings SET is_default = 1, updated_at = ? WHERE id = ?', variables: [Variable.withInt(now), Variable.withString(id)], updates: {_db.printerSettingsTable});
      if (changed != 1) throw StateError('Could not select the printer profile.');
    });
  }

  Future<void> recordConnected(String id) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    await _db.customStatement('UPDATE printer_settings SET last_connected_at = ?, updated_at = ? WHERE id = ?', [now, now, id]);
  }

  Future<void> delete(String id) async {
    final rows = await _db.customSelect('SELECT is_default FROM printer_settings WHERE id = ? LIMIT 1', variables: [Variable.withString(id)]).get();
    if (rows.isEmpty) return;
    final wasDefault = rows.first.read<int>('is_default') == 1;
    await _db.customStatement('DELETE FROM printer_settings WHERE id = ?', [id]);
    if (wasDefault) {
      final next = await _db.customSelect('SELECT id FROM printer_settings ORDER BY updated_at DESC LIMIT 1').get();
      if (next.isNotEmpty) await setDefault(next.first.read<String>('id'));
    }
  }

  PrinterProfile _fromRow(QueryRow row) => PrinterProfile(
    id: row.read<String>('id'),
    displayName: row.read<String>('display_name'),
    adapterType: row.read<String>('adapter_type'),
    hardwareIdentifier: row.read<String>('hardware_identifier'),
    paperSize: row.read<String>('paper_size'),
    cutMode: row.read<String>('cut_mode'),
    colorProfile: row.readNullable<String>('color_profile'),
    isDefault: row.read<int>('is_default') == 1,
    lastConnectedAt: row.readNullable<int>('last_connected_at') == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(
            row.read<int>('last_connected_at') > 1000000000000
                ? row.read<int>('last_connected_at')
                : row.read<int>('last_connected_at') * 1000,
            isUtc: true,
          ),
  );
}

import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Opens the local SQLite database inside the application support directory
/// using Drift's background isolate executor to prevent UI jank.
QueryExecutor openStudioDatabaseExecutor({String? customDirectoryPath}) {
  return LazyDatabase(() async {
    final Directory dbDir;
    if (customDirectoryPath != null) {
      dbDir = Directory(customDirectoryPath);
    } else {
      final appSupport = await getApplicationSupportDirectory();
      dbDir = Directory(p.join(appSupport.path, 'IndianBoothsStudio', 'db'));
    }

    if (!await dbDir.exists()) {
      await dbDir.create(recursive: true);
    }

    final file = File(p.join(dbDir.path, 'studio.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}

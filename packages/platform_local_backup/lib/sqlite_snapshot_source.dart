/// Native-only SQLite snapshot and atomic restore for local backup (#2166).
///
/// Kept out of `platform_local_backup.dart` so web builds that import the
/// core library never pull in `dart:ffi` SQLite.
library;

export 'src/sqlite_snapshot_source.dart';

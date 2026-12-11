import 'package:drift_flutter/drift_flutter.dart';
import 'package:nysana_sync/nysana_sync.dart';

/// Opens the phone's training diary database (its own file,
/// `nysana_training`). On the web it is SQLite in the browser: the page
/// serves `/sqlite3.wasm` (sqlite3 3.5.2) and `/drift_worker.js`
/// (drift 2.36.0) from `web/`; update both with those packages.
Future<TrainingStore> openTrainingStore() => DriftTrainingStore.open(
  driftDatabase(
    name: 'nysana_training',
    web: DriftWebOptions(
      sqlite3Wasm: Uri.parse('/sqlite3.wasm'),
      driftWorker: Uri.parse('/drift_worker.js'),
    ),
  ),
);

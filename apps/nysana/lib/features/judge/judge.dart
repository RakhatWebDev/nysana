/// Judge mode (platform spec §4.1, T22): «Судейство» lists the judge's
/// assignments (`judge_work`), «Мои мишени» starts work (device + lease)
/// and takes ends into the sync engine's offline queue. A module of its own
/// with no dependency on training or the league, so a separate judge app
/// can be built from the same code.
library;

export 'judge_desk.dart';
export 'judge_home_screen.dart';
export 'judge_match_screen.dart';
export 'judge_providers.dart';
export 'judge_targets_screen.dart';

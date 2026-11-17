/// Judge mode (platform spec §4.1): assigned targets, end entry and the
/// offline queue. A module of its own with no dependency on training or the
/// league, so a separate judge app can be built from the same code. Stage 2
/// adds its routes under `/judge/...`, reached from a tournament; nothing
/// here yet.
library;

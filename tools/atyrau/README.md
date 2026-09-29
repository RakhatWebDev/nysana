# tools/atyrau

Import and acceptance tool for ALTYN ORDA Atyrau (subproject 5).
Design: `docs/superpowers/specs/2026-09-29-nysana-import-design.md`.

Implemented so far: `synth` (commands without an implementation say so and
exit 1). Exit codes: 0 success, 1 error, 2 undescribed
discrepancies or unresolved precheck items.

```
dart run bin/atyrau.dart help
```

## Synthetic export

```
dart run bin/atyrau.dart synth --seed 1 --out /tmp/synth
```

writes `export/` (the exact layout and manifest of `backup_firestore.mjs
--full`), `protocols/copy_a` and `protocols/copy_b` (two transcriptions of the
protocols, keys only) and `synth_manifest.json` (every planted case). The same
seed gives byte-identical files; all names are pseudonyms.

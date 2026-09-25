### Task 1: `coreVersion` в ядре

**Files:** Create `packages/core/lib/src/version.dart`; Modify `packages/core/lib/nysana_core.dart`; Test `packages/core/test/version_test.dart`.

**Interfaces:** Produces `const String coreVersion = '1.0.0';` (семвер; комментарий: меняется при любом изменении результатов свёртки; golden-дайджесты ядра — сигнал).

- [ ] Тест: `coreVersion` соответствует `^\d+\.\d+\.\d+$`; экспортируется из `package:nysana_core/nysana_core.dart`.
- [ ] Реализация, `dart test -p vm,chrome`, format/analyze. Commit `feat(core): coreVersion`.


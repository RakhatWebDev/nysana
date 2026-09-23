# nysana

Monorepo платформы NysanaLive. Спецификация: `docs/superpowers/specs/2026-09-23-nysanalive-core-design.md`.

- `packages/core` — `nysana_core`: правила и подсчёт (чистый Dart).

## nysana_core — проверки

```
cd packages/core
dart pub get
dart analyze
dart test -p vm,chrome
dart run tool/export_schemas.dart build/schemas      # схемы для миграций (подпроект 2)
dart run tool/export_schemas.dart test/golden        # обновить снимок схем (осознанно!)
dart run tool/gen_golden_digests.dart                # обновить golden-дайджесты (только при намеренном изменении итогов)
```

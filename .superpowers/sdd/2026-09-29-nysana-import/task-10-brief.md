### Task 10: `run`, README, CI

**Files:** `lib/src/run.dart`, `tools/atyrau/README.md`, `.github/workflows/atyrau.yml`, раздел в корневом `README.md`.

**Contract:** `run --export <dir> --expected <dir>` на чистом локальном Supabase (`db reset` по флагу) — `precheck → import → recompute → compare`, остановка на первом шаге с кодом ≠ 0. README для владельца: выгрузка (`backup_firestore.mjs --full`), шифрование архива (`7z -p -mhe=on` или `age`), расшифровка во временную папку, прогон, решения по отчётам, повтор, удаление временной папки; псевдонимы и где хранится их таблица. CI: весь `run` на синтетике.

**Tests:** CI-прогон `run` на синтетике — код 0.

- [ ] Commit `feat(atyrau): one-command run, runbook and CI`.

**Note (after Tasks 4–6):** command handlers take `(args, out, err)`; raw values from source documents are never written to files — use the masking helper (`value #<hash8> (N chars)`) as precheck does.

**Note (after Tasks 7–8 review):** `recompute`/`catchUp` folds every tournament with pending work in the DB — the runbook must say to run on a clean local stack (db reset), not against a shared/production DB. Runbook must also create/link the operator app_user for `--operator` and say when to switch `import_mode` off (after acceptance).

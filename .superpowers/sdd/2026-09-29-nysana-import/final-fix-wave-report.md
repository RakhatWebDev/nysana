# Final fix wave — report

| item | commit | RED | GREEN | tests |
|---|---|---|---|---|
| 1 Critical worker privilege (uuid_v7 security definer, migration 20260930000100) | 5353a46 | pgTAP worker_role: 3/9 fail `42501 permission denied for schema extensions` (uuid_v7 as nysana_worker, as nysana_import, enqueue); worker IT core_version_test: worker exits "worker failed … 42501" at PgStore.enqueueRecomputeJob ← checkCoreVersion ← runWorker | worker_role 9/9; core_version_test passes (cursor → coreVersion, core_version job queued, worker stays active, exit 0) | pgTAP PASS 31 files/946; worker IT 51/51; db_it 14/14; sync IT 15/15; `has_schema_privilege(nysana_worker, extensions, usage)` = f after the Dart ITs (installers revoke helpers.psql's grant) |

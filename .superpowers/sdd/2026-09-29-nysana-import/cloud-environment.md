# Cloud environment (read after implementer/reviewer instructions)

- Repository: `/home/user/nysana-import` (git worktree, branch `feat/import`). Another worktree `/home/user/nysana` (branch `feat/sync`) is used by other work — do not touch it.
- Old app (read-only schema source): `/home/user/asia_championsip`. NEVER open, copy or print files with real people's data (exports, `tools/backups/`, roster CSVs, anything with names/phones/documents). Read code only (`lib/`, `tools/*.mjs`, `firestore.rules`).
- Dart SDK 3.10.7: `export PATH=/opt/dart-sdk/bin:$PATH` in each Bash call that uses `dart`.
- Supabase CLI: `npx supabase …` from `/home/user/nysana-import` (run `npm ci` there once if `node_modules` is missing). The local stack is shared with the other worktree (Postgres 17 on 127.0.0.1:54322, postgres/postgres). A `db reset` from this worktree applies THIS branch's migrations — the other worktree's tests may then fail until it resets again; that is expected. If the stack is down: start dockerd if needed, then `npx supabase start -x studio,imgproxy,storage-api,edge-runtime,logflare,vector,mailpit,postgres-meta`.
- Verification: `npx supabase db reset && npx supabase test db` → `Result: PASS`. A single pgTAP file: `cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f <file>.test.sql`.
- Commit trailer (exactly these two lines at the end of every commit message):

  ```
  Co-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>
  Claude-Session: https://claude.ai/code/session_01TXYAywRpRw63WggQ6zJ7a3
  ```
- Do not push; the controller pushes.

# Cloud environment overrides (read after implementer/reviewer instructions)

From Task 9 on, the work runs in a Linux cloud container, not on the owner's Windows machine. Wherever the instructions mention Windows paths, use these instead:

- Repository: `/home/user/nysana` (branch `feat/db-schema`). All `C:\Users\rzhus\nysana-wt\db\...` paths map to `/home/user/nysana/...`.
- Shell: plain bash (Linux). No Git Bash quirks, no CRLF.
- Dart SDK 3.10.7: `/opt/dart-sdk/bin` — run `export PATH=/opt/dart-sdk/bin:$PATH` in each Bash call that uses `dart`.
- Chrome for `dart test -p chrome` (root needs --no-sandbox): `export CHROME_EXECUTABLE=/opt/chrome-nosandbox`.
- Supabase CLI: `npx supabase …` from `/home/user/nysana` (2.117.0, installed via `npm ci`). The local stack is already running (Postgres 17 on 127.0.0.1:54322). If it is down: `npx supabase start -x studio,imgproxy,storage-api,edge-runtime,logflare,vector,mailpit,postgres-meta`.
- Verification: `npx supabase db reset && npx supabase test db` → `Result: PASS`. `npx supabase test db <file>` does not work here; a single file can be run as `cd supabase/tests && PGPASSWORD=postgres psql -h 127.0.0.1 -p 54322 -U postgres -f <file>.test.sql` (the `\ir` include resolves from that directory).
- Commit trailer (use exactly these two lines at the end of every commit message, instead of any other trailer):

  ```
  Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
  Claude-Session: https://claude.ai/code/session_01TXYAywRpRw63WggQ6zJ7a3
  ```
- Do not push; the controller pushes.

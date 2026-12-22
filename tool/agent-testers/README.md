# AI testers on phones (mobile-agent-testers)

[mobile-agent-testers](https://github.com/pierridotite/mobile-agent-testers)
runs Claude Code agents on Android emulators in GitHub Actions; each plays a
persona and writes an encrypted bug report with screenshots. It lives in its
own **public** repo made from that template (free runners), not here.

## One-time setup (owner's PC)
```powershell
gh repo create nysana-testers --public --template pierridotite/mobile-agent-testers --clone
cd nysana-testers; .\setup.ps1        # key pair (stays on the PC) + secrets + Claude token
```
Then in the testers repo:
- secret `BUILD_ARGS` = the app config JSON (`config/<name>.json`: `NYSANA_API_URL`,
  `NYSANA_ANON_KEY`; anon key only, never a service key). `build-android.sh` reads it.
- copy `brief.md` from this folder to `briefs/nysana.md`.

## A run (Android only so far; the iOS project is in `apps/nysana/ios`)
```bash
gh workflow run agent-testers.yml -f source_repo=RakhatWebDev/nysana \
  -f app_dir=apps/nysana -f app_id=kz.nysana.live \
  -f android_build='bash ../../tool/agent-testers/build-android.sh' \
  -f apk_path=build/app/outputs/flutter-apk/app-debug.apk \
  -f brief=briefs/nysana.md -f android_personas=olga,grace -f ios_personas=none
bash scripts/collect.sh <run id>      # decrypts into runs/<id>/SUMMARY.md
```
The build talks to the live server, so `brief.md` keeps the agents signed out
and away from e-mail codes and club requests.

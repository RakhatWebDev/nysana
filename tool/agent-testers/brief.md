# Mission: test Nysana as a traditional archer opening it for the first time

Follow AGENT_BRIEF.md (tools, rules, final report) with these changes.

## The app
Nysana is an app for traditional Kazakh archery (Пута, Қалқан, Жамбы):
public tournament results, archer profiles (Nysana ID like KZ-10001),
trainings (sessions, ends of arrows on a target, timer, match, drills,
journal) and clubs. Languages: Russian, Kazakh, English.

## It talks to the real server
This build uses the live Nysana server. So:
- Do NOT sign in and do NOT ask for an e-mail code: every request sends a real
  e-mail. Open the sign-in screen once to check its layout and texts, then go back.
  The sign-in wall itself is not a bug; report only what is wrong on its screen.
- Do not use Google sign-in.
- Do not join a club or send a request to anyone.

## What to cover (in this order, about 30 actions)
1. First launch: language, onboarding, the main screen.
2. Tournaments: find the public ALTYN ORDA tournament in Atyrau, open
   its results, a stage, a match, an archer's public page.
3. Trainings without signing in: start a training session, enter a few ends
   of arrows on the target, use the timer; then look at the history.
4. Switch the app language (ru / kk / en) and look for untranslated or cut text.
5. Layout on this device and large text, as in AGENT_BRIEF.md.

Write the report in English; quote Russian/Kazakh UI text as it appears.

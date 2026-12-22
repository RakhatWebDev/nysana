"""The archer's phone without a network, end to end on an Android emulator.

Signs in on a LOCAL Supabase, starts a training, switches airplane mode on,
records three ends, kills the app, opens it again, switches the network back
and checks that the server has exactly these three ends. Run by
.github/workflows/offline-android.yml; needs adb, psql and the APK installed.
Taps by the texts a screen reader gets, so it sees what a person sees.
"""

import json
import os
import re
import subprocess
import sys
import time
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

APP = "kz.nysana.live"
EMAIL = "archer@example.test"
API = "http://127.0.0.1:54321"
MAIL = "http://127.0.0.1:54324"
DB = "postgresql://postgres:postgres@127.0.0.1:54322/postgres"
OUT = Path("offline-android")
HITS = [3, 4, 5]
shots = 0


def adb(*args, check=True):
    r = subprocess.run(["adb", *args], capture_output=True, text=True, timeout=90)
    if check and r.returncode != 0:
        raise RuntimeError(f"adb {args}: {r.stdout}{r.stderr}")
    return r.stdout


def shell(cmd, check=True):
    return adb("shell", cmd, check=check)


def shot(name):
    global shots
    shots += 1
    png = subprocess.run(
        ["adb", "exec-out", "screencap", "-p"], capture_output=True, timeout=60
    ).stdout
    (OUT / f"{shots:02}-{name}.png").write_bytes(png)


def nodes():
    """[(label, class, (x, y) of the centre)], top to bottom."""
    shell("rm -f /sdcard/ui.xml", check=False)
    shell("uiautomator dump /sdcard/ui.xml", check=False)
    xml = shell("cat /sdcard/ui.xml", check=False)
    if "<hierarchy" not in xml:
        return []
    found = []
    for n in ET.fromstring(xml[xml.index("<?xml") :]).iter("node"):
        label = " ".join(
            x for x in (n.get("text"), n.get("content-desc"), n.get("hint")) if x
        )
        x1, y1, x2, y2 = map(int, re.findall(r"-?\d+", n.get("bounds")))
        found.append((label, n.get("class"), ((x1 + x2) // 2, (y1 + y2) // 2)))
    return sorted(found, key=lambda n: n[2][1])


def wait(what, match, seconds=60):
    end = time.time() + seconds
    seen = []
    while time.time() < end:
        seen = nodes()
        hit = [n for n in seen if match(n)]
        if hit:
            return hit
        time.sleep(1)
    raise AssertionError(f"no {what} on the screen; it shows {[n[0] for n in seen]}")


def see(text, seconds=60):
    return wait(f"«{text}»", lambda n: text in n[0], seconds)


def tap(node):
    x, y = node[2]
    shell(f"input tap {x} {y}")
    time.sleep(1)


def tap_text(text, exact=False):
    hit = wait(
        f"«{text}»", lambda n: n[0].strip() == text if exact else text in n[0]
    )
    tap(hit[-1])


def type_into_field(text):
    tap(wait("a text field", lambda n: "EditText" in (n[1] or ""))[-1])
    shell(f"input text {text}")
    time.sleep(1)


def post(path, body, key, token=None):
    request = urllib.request.Request(
        API + path,
        json.dumps(body).encode(),
        {
            "apikey": key,
            "Authorization": f"Bearer {token or key}",
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(request, timeout=30) as r:
        return json.load(r)


def test_archer():
    """A test person with a profile on the local server: the diary goes
    there only for a registered person."""
    login = {"email": EMAIL, "password": "local-test-only"}
    post(
        "/auth/v1/admin/users",
        {**login, "email_confirm": True},
        os.environ["SERVICE_ROLE_KEY"],
    )
    anon = os.environ["ANON_KEY"]
    token = post("/auth/v1/token?grant_type=password", login, anon)["access_token"]
    names = {"ru": {"family_name": "Тестов", "given_name": "Лучник"}}
    person = {
        "p_names": names,
        "p_birth_date": "1990-01-01",
        "p_sex": "m",
        "p_country": "KZ",
    }
    post("/rest/v1/rpc/register_self", person, anon, token)


def sign_in_code():
    for _ in range(30):
        with urllib.request.urlopen(f"{MAIL}/api/v1/messages", timeout=10) as r:
            messages = json.load(r)["messages"]
        if messages:
            url = f"{MAIL}/api/v1/message/{messages[0]['ID']}"
            with urllib.request.urlopen(url, timeout=10) as r:
                return re.search(r"\b\d{6}\b", json.load(r)["Text"]).group()
        time.sleep(1)
    raise AssertionError("no sign-in email")


def server_ends():
    """Hits of every end on the server in order: a repeat would show."""
    out = subprocess.run(
        ["psql", DB, "-tAc",
         "select hits from public.training_end where deleted_at is null "
         "order by position, id"],
        capture_output=True, text=True, check=True,
    ).stdout
    return [int(x) for x in out.split()]


def airplane(on):
    shell(f"cmd connectivity airplane-mode {'enable' if on else 'disable'}")
    for _ in range(60):
        up = "1 received" in shell("ping -c 1 -W 1 10.0.2.2", check=False)
        if up != on:
            return
        time.sleep(1)
    raise AssertionError(f"airplane mode {on}: the network did not follow")


def open_app():
    shell(f"am start -W -n {APP}/.MainActivity")


def equal(what, got, expected):
    if got != expected:
        raise AssertionError(f"{what}: {got}, expected {expected}")
    print(f"ok: {what}: {got}", flush=True)


def scenario():
    test_archer()
    # A slow emulator's own launcher may «not respond» right after the boot.
    shell("settings put global hide_error_dialogs 1")
    # The system's question about notifications would cover the pad.
    shell(f"pm grant {APP} android.permission.POST_NOTIFICATIONS")
    open_app()
    tap_text("Тренировки")
    shot("guest")
    tap_text("Войти")
    type_into_field(EMAIL)
    tap_text("Получить код")
    see("6-значный код")
    type_into_field(sign_in_code())
    shot("code")
    # The code may be sent by itself after the sixth digit.
    button = [n for n in nodes() if n[0].strip() == "Войти"]
    if button:
        tap(button[-1])
    time.sleep(5)
    shot("signed-in")
    if not any("Начать тренировку" in n[0] for n in nodes()):
        tap_text("Тренировки")
    tap_text("Начать тренировку")
    tap_text("Начать блок")
    see("Подход 1")
    see("Отправлено")
    shot("training-online")

    airplane(True)
    for i, h in enumerate(HITS):
        tap_text(str(h), exact=True)
        see(f"Подход {i + 2}")
    see("Сохранено на телефоне")
    shot("three-ends-offline")
    equal("ends on the server while offline", server_ends(), [])

    shell(f"am force-stop {APP}")
    equal("the app is closed", shell(f"pidof {APP}", check=False).strip(), "")
    open_app()
    tap_text("Тренировки")
    tap_text("Тренировка идёт")
    see("Подход 4")
    see("12/15")
    see("Сохранено на телефоне")
    shot("reopened-offline")
    equal("ends on the server after reopening offline", server_ends(), [])

    # Another app is in front while the network comes back.
    shell("input keyevent KEYCODE_HOME")
    airplane(False)
    open_app()
    see("Отправлено", 90)
    see("12/15")
    shot("back-online")
    equal("ends on the server", server_ends(), HITS)

    # Closed and opened once more: nothing is sent twice.
    shell(f"am force-stop {APP}")
    open_app()
    tap_text("Тренировки")
    tap_text("Тренировка идёт")
    see("12/15")
    see("Отправлено")
    time.sleep(5)
    equal("ends on the server after one more start", server_ends(), HITS)


def main():
    OUT.mkdir(exist_ok=True)
    try:
        scenario()
    except Exception as e:
        print(f"FAILED: {e}", flush=True)
        shot("failed")
        print(shell("logcat -d -s flutter:V AndroidRuntime:E", check=False)[-6000:])
        return 1
    print("The training survived.", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())

"""Verify the actual release APK through onboarding and the manual-entry path."""
import re
import os
import secrets
from pathlib import Path
import subprocess
import time
import xml.etree.ElementTree as ET

PACKAGE = "com.budgetboss.budget_boss"

def adb(*args):
    return subprocess.check_output(["adb", *args], text=True, stderr=subprocess.STDOUT)

def screen():
    adb("shell", "uiautomator", "dump", "/sdcard/budget-boss-smoke.xml")
    return ET.fromstring(adb("shell", "cat", "/sdcard/budget-boss-smoke.xml"))

def find(label, *, tap=False, seconds=45, exact=False, clickable=False):
    labels = (label,) if isinstance(label, str) else label
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        try:
            root = screen()
            for node in root.iter("node"):
                text = node.get("text", "") + " " + node.get("content-desc", "")
                values = [node.get("text", ""), node.get("content-desc", "")]
                matches = any(
                    (option.casefold() in [line.strip().casefold() for value in values for line in value.splitlines()])
                    if exact else (option.lower() in text.lower())
                    for option in labels
                )
                if matches and (not clickable or node.get("clickable") == "true"):
                    if tap:
                        x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds", "")))
                        adb("shell", "input", "tap", str((x1+x2)//2), str((y1+y2)//2))
                    print("Verified:", label, flush=True)
                    return
        except (subprocess.CalledProcessError, ET.ParseError, ValueError):
            pass
        time.sleep(1)
    # Expose only hard-coded labels and stage codes on this synthetic emulator.
    # Never print UI dumps, exception bodies, message text or database arguments.
    log = adb("logcat", "-d", "-s", "flutter:I")
    stages = re.findall(r'Vault status (directory|envelope|encoding|migration|connection|ready|registration|platform|argument|filesystem|configure|cipher|schema|migration_lock|migration_source|migration_integrity|migration_journal|migration_attach|migration_export|migration_compare|migration_verify|migration_replace|migration_copy_key|migration_copy_integrity|migration_copy_version|migration_copy_header|migration_copy_hmac|migration_sidecars|migration_empty_sidecar|migration_source_journal|migration_source_wal|migration_source_shm|migration_stage_journal|migration_stage_wal|migration_stage_shm)\b', log)
    print("Storage stages:", stages, flush=True)
    try:
        tree = ET.tostring(screen(), encoding="unicode")
        for marker in ("Could not load your local records", "All Wallets", "Welcome to", "Enter PIN", "Too many attempts", "Settings", "Retry"):
            if marker in tree:
                print("Visible control:", marker, flush=True)
    except (subprocess.CalledProcessError, ET.ParseError):
        pass
    raise RuntimeError("Screen did not show: " + str(label))

def enter_pin(pin):
    # Match the entire numeric key and keep the temporary PIN out of CI output.
    keys = {}
    for node in screen().iter("node"):
        text = (node.get("text") or node.get("content-desc") or "").strip()
        if text in pin and len(text) == 1:
            x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds", "")))
            keys[text] = (str((x1+x2)//2), str((y1+y2)//2))
    for digit in pin:
        adb("shell", "input", "tap", *keys[digit])
        time.sleep(0.15)

# Use only fictional records on the disposable CI emulator. Creating them
# through the actual UI also checks that prior versions wrote usable data.
MERCHANT = "CipherMigrationFixture"
GOAL = "CipherReserveFixture"
AMOUNT = "14.35"
CATEGORY = "Food & Groceries"

def click(label, *, exact=True):
    find(label, tap=True, exact=exact, clickable=True)

def type_field(index, value, *, replace=False):
    # Flutter exposes editable semantics separately from floating input labels.
    # Locate the editable controls by class and vertical position, not by text.
    deadline = time.monotonic() + 25
    fields = []
    while time.monotonic() < deadline:
        try:
            fields = []
            for node in screen().iter("node"):
                if node.get("class") == "android.widget.EditText":
                    x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds", "")))
                    if x2 > x1 and y2 > y1:
                        fields.append((y1, x1, (x1+x2)//2, (y1+y2)//2))
            fields.sort()
            if len(fields) > index:
                break
        except (subprocess.CalledProcessError, ET.ParseError, ValueError):
            pass
        time.sleep(1)
    if len(fields) <= index:
        raise RuntimeError("Editable control missing: expected index " + str(index))
    _, _, x, y = fields[index]
    adb("shell", "input", "tap", str(x), str(y))
    time.sleep(.5)
    if replace:
        adb("shell", "input", "keyevent", "KEYCODE_MOVE_END")
        adb("shell", "input", "keyevent", *["KEYCODE_DEL"] * 24)
    adb("shell", "input", "text", value)
    if re.search(r"m(?:InputShown|IsInputViewShown|ShowRequested)=true",
                 adb("shell", "dumpsys", "input_method")):
        adb("shell", "input", "keyevent", "KEYCODE_BACK")
    time.sleep(.5)

def create_fixture():
    click("Add")
    find("Add Transaction")
    type_field(0, AMOUNT)
    type_field(1, MERCHANT)
    click("Category", exact=False)
    click(CATEGORY, exact=False)
    click("Add Transaction")
    find("Reported wallet balances")
    click("Activity")
    find("Transactions")
    find(MERCHANT)
    find(AMOUNT)
    click("Budgets")
    click("Create Budget")
    click("Category", exact=False)
    click(CATEGORY, exact=False)
    type_field(0, "200")
    click("Create Budget")
    find(CATEGORY)
    find("of GH₵200")
    click("Goals")
    click("Create Goal")
    type_field(0, GOAL)
    type_field(1, "500")
    click("Create Goal")
    find(GOAL)
    click("Add")
    type_field(0, "35")
    click("Save")
    find("GH₵ 35.00")
    click("Home")
    find("Reported wallet balances")
    print("BUDGET_BOSS_FIXTURE_WRITTEN", flush=True)

def verify_fixture():
    find("Reported wallet balances")
    click("Activity")
    find("Transactions")
    find(MERCHANT)
    find(AMOUNT)
    click("Budgets")
    find(CATEGORY)
    find("of GH₵200")
    find("GH₵186 remaining")
    click("Goals")
    find(GOAL)
    find("GH₵ 35.00")
    find("of GH₵500 target")
    click("Home")
    find("Reported wallet balances")
    print("BUDGET_BOSS_FIXTURE_PRESERVED", flush=True)

previous = Path("dist/previous.apk")
if previous.is_file():
    print(adb("install", str(previous)))
    print(adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity"))
    find("Welcome to")
    find("Skip", tap=True)
    find("Reported wallet balances")
    create_fixture()
    verify_fixture()
    # Upgrade in place with the exact previously published signed APK and
    # populated database. A restart and the unique records prove retention.
    adb("shell", "am", "force-stop", PACKAGE)
    print(adb("install", "-r", "dist/budget-boss.apk"))
    print(adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity"))
    find("Reported wallet balances")
    verify_fixture()
    print("BUDGET_BOSS_TEMP_SIGNER_UPGRADE_SMOKE_OK" if os.environ.get("BUDGET_BOSS_TEMP_SIGNER") == "1" else "BUDGET_BOSS_SIGNED_UPGRADE_SMOKE_OK", flush=True)
else:
    print(adb("install", "dist/budget-boss.apk"))
    print(adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity"))
    find("Welcome to")
    find("Skip", tap=True)
    # Skip must allow use without requesting SMS permission.
    find("Reported wallet balances")
    create_fixture()
    verify_fixture()
# Force a new process to reopen the persisted Keystore envelope and database.
adb("shell", "am", "force-stop", PACKAGE)
adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity")
find("Reported wallet balances")
verify_fixture()
print("BUDGET_BOSS_COLD_REOPEN_OK", flush=True)
find("All Wallets")
find("Activity", tap=True)
find("Transactions")
find("Home", tap=True)
find("Settings", tap=True)
find("Settings")
# Find the actual SMS source selector on the settings list.
sizes=re.findall(r"(\d+)x(\d+)", adb("shell", "wm", "size"))
width,height=map(int,sizes[-1])
# Exercise the actual settings switch, Android permission and the shrinker-
# sensitive native scheduling cache. Toggle twice to force Gson to read back
# the stored list, not just create a first alarm.
def summary_switch(expected=None, tap=False):
    end = time.monotonic() + 30
    while time.monotonic() < end:
        root = screen()
        nodes = list(root.iter("node"))
        labels = [n for n in nodes if any("Daily Summary" in n.get(k, "") for k in ("text", "content-desc"))]
        for label in labels:
            x1, y1, x2, y2 = map(int, re.findall(r"\d+", label.get("bounds", "")))
            center = (y1 + y2) // 2
            candidates = []
            for node in nodes:
                if node.get("checkable") != "true":
                    continue
                a, b, c, d = map(int, re.findall(r"\d+", node.get("bounds", "")))
                if abs((b + d)//2 - center) < max(80, y2-y1+30):
                    candidates.append((abs((b+d)//2-center), a,b,c,d,node))
            if candidates:
                _, a,b,c,d,node = min(candidates, key=lambda v: v[0])
                state = node.get("checked") == "true"
                if expected is not None and state != expected:
                    continue
                if tap:
                    adb("shell", "input", "tap", str((a+c)//2), str((b+d)//2))
                return
        if not labels:
            adb("shell", "input", "swipe", str(width//2), str(int(height*.75)), str(width//2), str(int(height*.40)), "450")
        time.sleep(1)
    raise RuntimeError("Daily Summary switch did not reach expected state: " + str(expected))

def pending_daily_alarm():
    # The Android alarm dump identifies the broadcast PendingIntent's package.
    alarms = adb("shell", "dumpsys", "alarm")
    return any(PACKAGE in line and ("walarm" in line or "PendingIntentRecord" in line or "ScheduledNotificationReceiver" in line) for line in alarms.splitlines())

sdk = int(adb("shell", "getprop", "ro.build.version.sdk").strip())
if sdk >= 33:
    adb("shell", "pm", "revoke", PACKAGE, "android.permission.POST_NOTIFICATIONS")
    adb("shell", "am", "force-stop", PACKAGE)
    adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity")
    find("Reported wallet balances")
    find("Settings", tap=True)
    summary_switch(expected=False, tap=True)
    find(["Don't allow", "Don’t allow"], tap=True, seconds=15)
    summary_switch(expected=False)
    adb("shell", "pm", "grant", PACKAGE, "android.permission.POST_NOTIFICATIONS")
    # A shell permission change does not reproduce an activity permission
    # callback; relaunch as a user returning from Android app settings.
    # Keep the denial and granted-state assertions, and verify actual grant.
    permissions = adb("shell", "dumpsys", "package", PACKAGE)
    assert re.search(r"android\.permission\.POST_NOTIFICATIONS: granted=true", permissions)
    adb("shell", "am", "force-stop", PACKAGE)
    adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity")
    find("Reported wallet balances")
    find("Settings", tap=True)
    summary_switch(expected=False)
summary_switch(expected=False, tap=True)
summary_switch(expected=True)
assert pending_daily_alarm(), "Android did not retain a Budget Boss alarm"
summary_switch(expected=True, tap=True)
summary_switch(expected=False)
summary_switch(expected=False, tap=True)
summary_switch(expected=True)
assert pending_daily_alarm(), "Android did not restore the reminder after re-enabling"
# Android force-stop cancels alarms; an opted-in reminder must be rebuilt when
# the user opens the app again, even if the plugin cache still lists it.
adb("shell", "am", "force-stop", PACKAGE)
adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity")
find("Reported wallet balances")
find("Settings", tap=True)
summary_switch(expected=True)
assert pending_daily_alarm(), "Daily reminder not rebuilt after reopening"
summary_switch(expected=True, tap=True)
summary_switch(expected=False)
print("BUDGET_BOSS_DAILY_REMINDER_PERMISSION_SCHEDULE_REOPEN_OK", flush=True)
# Return to the top for the existing PIN and SIM settings checks.
for _ in range(5):
    adb("shell", "input", "swipe", str(width//2), str(int(height*.25)), str(width//2), str(int(height*.8)), "400")
# The clean emulator has no device credential. Exercise app PIN setup and
# reauthentication before changing which SIMs are imported.
pin = "".join(secrets.choice("0123456789") for _ in range(6))
for _ in range(6):
    try:
        find("PIN Lock", tap=True, seconds=4)
        break
    except RuntimeError:
        adb("shell","input","swipe",str(width//2),str(int(height*0.70)),str(width//2),str(int(height*0.40)),"500")
find("Create a 6-Digit PIN")
enter_pin(pin)
find("Confirm your PIN")
enter_pin(pin)
find("PIN Lock")
for _ in range(7):
    try:
        find("SMS source", tap=True, seconds=4)
        break
    except RuntimeError:
        adb("shell","input","swipe",str(width//2),str(int(height*0.80)),str(width//2),str(int(height*0.30)),"500")
else:
    raise RuntimeError("SMS source selector missing")
find("Enter PIN to Unlock")
enter_pin(pin)
find("All SIMs")
# A single-SIM emulator is sufficient to verify the real Android channel.
# Physical dual-SIM identity and real carrier SMS are covered by synthetic
# unit tests, not claimed to be hardware-tested here.
adb("shell","pm","grant",PACKAGE,"android.permission.READ_PHONE_STATE")
find("Choose individual SIM", tap=True)
find(["SIM 1", "SIM 2", "SIM profile", "No active SIMs were reported"])
find("Save source",tap=True)
find("SMS source")
# Exercise native installed-package lookup and the manual update screen.
for _ in range(8):
    try:
        find("App updates", tap=True, seconds=4)
        break
    except RuntimeError:
        adb("shell","input","swipe",str(width//2),str(int(height*0.80)),str(width//2),str(int(height*0.25)),"500")
else:
    raise RuntimeError("App updates entry missing")
find("App updates")
find("Installed: v")
find(["No verified in-app update", "latest verified version", "is available", "Could not check for updates"], seconds=90)
# Export through the real dashboard UI and native Android chooser. Only this
# disposable emulator is rooted so we can inspect the exact shared PDF bytes;
# the released app never obtains root or exposes a test data endpoint.
# Cold reopen from the updater instead of relying on system back-stack
# behavior across Flutter/Android navigation modes. Preserve the existing PIN.
adb("shell", "am", "force-stop", PACKAGE)
adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity")
find("Enter PIN to Unlock")
enter_pin(pin)
find("Reported wallet balances")
click("Export")
find("Export Data")
find("Export as PDF", tap=True)
find("Enter PIN to Unlock")
enter_pin(pin)
end = time.monotonic() + 60
while time.monotonic() < end:
    activity = adb("shell", "dumpsys", "activity", "activities")
    if re.search(r"(?:mResumedActivity|topResumedActivity).*?(?:ChooserActivity|ResolverActivity)", activity, re.I):
        break
    time.sleep(1)
else:
    raise RuntimeError("Export did not open the Android share chooser")
adb("root")
adb("wait-for-device")
files = adb("shell", "find", f"/data/user/0/{PACKAGE}/cache/share_plus", "-type", "f", "-name", "*.pdf").splitlines()
assert len(files) == 1, "Expected one uniquely named shared PDF"
pdf_bytes = subprocess.check_output(["adb", "exec-out", "cat", files[0].strip()])
assert pdf_bytes.startswith(b"%PDF-") and b"%%EOF" in pdf_bytes[-128:], "Shared file is not a complete PDF"
report = Path("dist/verified-export.pdf")
try:
    report.write_bytes(pdf_bytes)
    extracted = subprocess.check_output(["pdftotext", "-layout", str(report), "-"], text=True)
    assert MERCHANT in extracted and "GHS " + AMOUNT in extracted, "PDF lost the fixture transaction"
    assert "Total Transactions: 1" in extracted and "All Wallets" in extracted
finally:
    report.unlink(missing_ok=True)
adb("shell", "input", "keyevent", "KEYCODE_BACK")
# Android's privacy lock may activate after the chooser; unlock if needed.
try:
    find("Enter PIN to Unlock", seconds=3)
    enter_pin(pin)
except RuntimeError:
    pass
find("Reported wallet balances")
print("BUDGET_BOSS_PDF_EXPORT_NATIVE_CHOOSER_OK", flush=True)
# v1.5.0's actual release entry points. Do this after the original fixture
# and PDF assertions so their exact historic transaction count stays intact.
def scroll_to(label, *, tap=False, direction="down"):
    for i in range(9):
        try:
            find(label, tap=tap, seconds=3)
            return
        except RuntimeError:
            start, end = ((.80, .30) if direction == "down" else (.28, .82))
            adb("shell", "input", "swipe", str(width//2), str(int(height*start)),
                str(width//2), str(int(height*end)), "500")
    raise RuntimeError("Cannot find new finance control: " + label)

# Two managed accounts; transfer principal is a neutral movement, the fee
# decreases the aggregate balance by exactly one cedi.
find("Settings", tap=True)
scroll_to("Custom accounts", tap=True)
find("Managed account total")
click("Add account")
type_field(0, "SmokeCash")
type_field(1, "100", replace=True)
click("Save account")
find("SmokeCash")
find("GH₵100.00")
click("Add account")
type_field(0, "SmokeBank")
click("Save account")
find("SmokeBank")
adb("shell", "input", "keyevent", "KEYCODE_BACK")
scroll_to("Transaction reconciliation", tap=True)
find("Suggested transfers")
click("New transfer")
click("From account", exact=False)
click("SmokeCash", exact=False)
click("To account", exact=False)
click("SmokeBank", exact=False)
type_field(0, "10")
type_field(1, "1", replace=True)
click("Record transfer")
find("Transfer • Own-account transfer")
adb("shell", "input", "keyevent", "KEYCODE_BACK")
scroll_to("Custom accounts", tap=True, direction="up")
find("GH₵89.00")
find("GH₵10.00")
find("GH₵99.00")
print("BUDGET_BOSS_MANAGED_ACCOUNTS_TRANSFER_OK", flush=True)
adb("shell", "input", "keyevent", "KEYCODE_BACK")
scroll_to("Recurring payments", tap=True)
find("Due & overdue")
click("Add schedule")
find("Add recurring schedule")
type_field(0, "SmokeMonthlyBill")
type_field(1, "25")
click("Category", exact=False)
click(CATEGORY, exact=False)
click("Save schedule")
find("SmokeMonthlyBill")
adb("shell", "am", "force-stop", PACKAGE)
adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity")
find("Enter PIN to Unlock")
enter_pin(pin)
find("Reported wallet balances")
# Confirm the new schema and recurring schedule survive a cold open.
find("Settings", tap=True)
scroll_to("Recurring payments", tap=True)
find("SmokeMonthlyBill")
find("Due & overdue")
print("BUDGET_BOSS_RECURRING_SCHEDULE_REOPEN_OK", flush=True)
assert adb("shell", "pidof", PACKAGE).strip()
print("BUDGET_BOSS_ANDROID_SMOKE_OK")

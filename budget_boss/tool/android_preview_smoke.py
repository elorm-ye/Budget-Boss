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

def type_field(index, value):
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
    # Older DropdownButtonFormField renders the label and menu rows
    # as non-clickable accessibility text. Tap the row center; if the
    # floating label doesn't open the menu, use the actual amount field
    # as an adjacent positional anchor for the dropdown.
    def choose_category():
        find(CATEGORY, tap=True, seconds=6, exact=False)
    try:
        find("Category", tap=True, seconds=5)
        choose_category()
    except RuntimeError:
        fields = []
        for node in screen().iter("node"):
            if node.get("class") == "android.widget.EditText":
                x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds", "")))
                if x2 > x1 and y2 > y1:
                    fields.append((y1, x1, x2, y2))
        if len(fields) != 1:
            raise RuntimeError("Legacy budget amount field not found")
        y1, x1, x2, y2 = fields[0]
        adb("shell", "input", "tap", str((x1+x2)//2), str(y1 - int((y2-y1)*0.8)))
        try:
            choose_category()
        except RuntimeError:
            # All data in this disposable emulator is synthetic.
            for node in screen().iter("node"):
                label = node.get("text", "") + " " + node.get("content-desc", "")
                if label.strip() and any(x in label for x in ("Category", "Budget", "Food", "Weekly", "Monthly", "Yearly", "Shopping", "Bills")):
                    print("Fixture control:", label, node.get("class"), node.get("bounds"), node.get("clickable"), flush=True)
            raise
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
assert adb("shell", "pidof", PACKAGE).strip()
print("BUDGET_BOSS_ANDROID_SMOKE_OK")

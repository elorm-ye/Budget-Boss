"""Verify the actual release APK through onboarding and the manual-entry path."""
import re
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

def find(label, *, tap=False, seconds=45):
    labels = (label,) if isinstance(label, str) else label
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        try:
            root = screen()
            for node in root.iter("node"):
                text = node.get("text", "") + " " + node.get("content-desc", "")
                if any(option.lower() in text.lower() for option in labels):
                    if tap:
                        x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds", "")))
                        adb("shell", "input", "tap", str((x1+x2)//2), str((y1+y2)//2))
                    print("Verified:", label, flush=True)
                    return
        except (subprocess.CalledProcessError, ET.ParseError, ValueError):
            pass
        time.sleep(1)
    raise RuntimeError("Screen did not show: " + label)

previous = Path("dist/previous.apk")
if previous.is_file():
    print(adb("install", str(previous)))
    print(adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity"))
    find("Welcome to")
    find("Skip", tap=True)
    find("Reported wallet balances")
    # Upgrade in place with the exact previously published signed APK. A
    # persisted onboarding preference proves the app data was retained.
    adb("shell", "am", "force-stop", PACKAGE)
    print(adb("install", "-r", "dist/budget-boss.apk"))
    print(adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity"))
    find("Reported wallet balances")
    print("BUDGET_BOSS_SIGNED_UPGRADE_SMOKE_OK", flush=True)
else:
    print(adb("install", "dist/budget-boss.apk"))
    print(adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity"))
    find("Welcome to")
    find("Skip", tap=True)
    # Skip must allow use without requesting SMS permission.
    find("Reported wallet balances")
find("All Wallets")
find("Activity", tap=True)
find("Transactions")
find("Home", tap=True)
find("Settings", tap=True)
find("Settings")
# Find the actual SMS source selector on the settings list.
sizes=re.findall(r"(\d+)x(\d+)", adb("shell", "wm", "size"))
width,height=map(int,sizes[-1])
for _ in range(7):
    try:
        find("SMS source", tap=True, seconds=4)
        break
    except RuntimeError:
        adb("shell","input","swipe",str(width//2),str(int(height*0.80)),str(width//2),str(int(height*0.30)),"500")
else:
    raise RuntimeError("SMS source selector missing")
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

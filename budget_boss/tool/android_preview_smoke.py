"""Verify the actual release APK through onboarding and the manual-entry path."""
import re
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
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        try:
            root = screen()
            for node in root.iter("node"):
                text = node.get("text", "") + " " + node.get("content-desc", "")
                if label.lower() in text.lower():
                    if tap:
                        x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds", "")))
                        adb("shell", "input", "tap", str((x1+x2)//2), str((y1+y2)//2))
                    print("Verified:", label, flush=True)
                    return
        except (subprocess.CalledProcessError, ET.ParseError, ValueError):
            pass
        time.sleep(1)
    raise RuntimeError("Screen did not show: " + label)

print(adb("install", "dist/budget-boss.apk"))
print(adb("shell", "am", "start", "-W", "-n", PACKAGE + "/.MainActivity"))
find("Welcome to")
find("Skip", tap=True)
# Skip must allow use without requesting SMS permission.
find("Latest MoMo Balance")
find("Activity", tap=True)
find("Transactions")
assert adb("shell", "pidof", PACKAGE).strip()
print("BUDGET_BOSS_ANDROID_SMOKE_OK")

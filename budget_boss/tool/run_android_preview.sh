#!/usr/bin/env bash
set -euo pipefail
if [[ -f dist/previous-test.apk ]]; then
  mv dist/previous-test.apk dist/previous.apk
  BUDGET_BOSS_TEMP_SIGNER=1 python3 budget_boss/tool/android_preview_smoke.py
  # Only the disposable debug-signed emulator installation is removed.
  # The permanently signed release path always upgrades in place.
  adb uninstall com.budgetboss.budget_boss
  rm dist/previous.apk
fi
python3 budget_boss/tool/android_preview_smoke.py

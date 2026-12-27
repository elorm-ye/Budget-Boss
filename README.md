<div align="center">

<img src="docs/banner.svg" alt="Budget Boss — Your money, your rules" width="100%">

# Budget Boss

**Personal finance for Ghanaian Mobile Money users.**

Track MoMo transactions, organise spending, set budgets and work towards savings goals in Ghana cedis (GH₵).

[![Download source](https://img.shields.io/badge/DOWNLOAD_SOURCE-0A8754?style=for-the-badge&logo=github&logoColor=white)](https://github.com/elorm-ye/Budget-Boss/archive/refs/heads/main.zip)

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)
[![Dart](https://img.shields.io/badge/Dart-3.11%2B-0175C2?logo=dart&logoColor=white)](https://dart.dev/)
![Android](https://img.shields.io/badge/Android-8.0%2B-3DDC84?logo=android&logoColor=111111)
![SQLite](https://img.shields.io/badge/SQLite-Local_storage-003B57?logo=sqlite&logoColor=white)

[Features](#features) · [Screenshots](#screenshots) · [Getting started](#getting-started) · [Privacy](#privacy-and-permissions)

</div>

## Overview

Budget Boss is an Android-first finance tracker built around the Ghanaian Mobile Money ecosystem. With SMS permission, it can parse recognised MoMo notifications and record transactions. You can also add transactions manually, plan spending by category, track savings goals and review spending insights in one place.

## Screenshots

<table>
  <tr>
    <td width="33%"><img src="docs/screenshots/dashboard.jpg" alt="Budget Boss dashboard with balance, income, expenses, quick actions and budgets" width="100%"></td>
    <td width="33%"><img src="docs/screenshots/transactions.jpg" alt="Transactions and search filters" width="100%"></td>
    <td width="33%"><img src="docs/screenshots/budgets.jpg" alt="Category budget cards with spending progress" width="100%"></td>
  </tr>
  <tr>
    <td align="center"><b>Dashboard</b></td>
    <td align="center"><b>Transactions</b></td>
    <td align="center"><b>Budgets</b></td>
  </tr>
</table>

<table align="center">
  <tr>
    <td width="50%"><img src="docs/screenshots/goals.jpg" alt="Savings goals with progress bars and target amounts" width="254"></td>
    <td width="50%"><img src="docs/screenshots/analytics.jpg" alt="Analytics showing cash flow and spending by category chart" width="254"></td>
  </tr>
  <tr>
    <td align="center"><b>Savings goals</b></td>
    <td align="center"><b>Analytics</b></td>
  </tr>
</table>

<sub>Real Flutter screens captured at mobile size with fictional demonstration transactions, budgets and goals. No private SMS or financial data was used.</sub>

## Features

| Feature | What it does |
| --- | --- |
| **MoMo tracking** | Import historical messages and listen for new SMS from recognised MTN, Vodafone/VodaCash and AirtelTigo/AT Money sender IDs. |
| **Dashboard** | Review the latest recorded balance, monthly income and expenses, budgets and recent transactions. |
| **Transaction history** | Add manual entries, automatically categorise recognised messages, and search or filter records. |
| **Budgets** | Set weekly or monthly category limits and monitor spending progress. |
| **Savings goals** | Choose a target amount, contribute manually and track progress towards a deadline. |
| **Analytics** | Review cash flow, category spending, top merchants and rule-based insights. |
| **Preferences** | Light/dark themes, notification settings, PIN and biometric lock options. |
| **Export** | Share transactions as CSV or PDF. |

MoMo parsing is rule-based and may not recognise every provider message format. Verify imported amounts and categories against your actual Mobile Money records.

## Getting started

### Build from source

The repository contains the Flutter application in `budget_boss/`. The root React/Vite files are not the mobile finance app.

Requirements: [Flutter](https://docs.flutter.dev/get-started/install) **3.41.9 or compatible newer version** (Dart 3.11.5+), Android SDK, JDK 17 and an Android 8.0+ device/emulator.

```bash
git clone https://github.com/elorm-ye/Budget-Boss.git
cd Budget-Boss/budget_boss
flutter pub get
flutter run
```

Build an Android APK locally:

```bash
flutter build apk --release
```

The resulting application is normally located at `build/app/outputs/flutter-apk/app-release.apk`. The existing release configuration uses development signing; it is not a production-signed Play Store build.

> The project currently has Android platform files only. No iOS build or public APK is published yet; the source download is a ZIP archive, not an installer.

## Privacy and permissions

Budget Boss uses a local SQLite database and does not require a bank login or Mobile Money PIN. It asks for Android SMS access to import and classify applicable messages. SMS permissions can be declined if you prefer manual entry. Treat downloaded builds and exports as sensitive: finance records and message text can contain personal information. Only grant permissions to a version you trust, and review records before relying on its calculations.

## Tech stack

| Layer | Implementation |
| --- | --- |
| User interface | Flutter, Dart, Material 3, Outfit typography |
| State | Provider |
| Storage | sqflite (SQLite), SharedPreferences |
| Mobile Money | another_telephony and rule-based SMS parser |
| Charts | fl_chart |
| Security | local_auth, flutter_secure_storage |
| Notifications | flutter_local_notifications |
| Exports | CSV, PDF, share_plus |

## Project structure

```text
budget_boss/
  lib/
    core/          App constants, categories, theme
    models/        Transaction, budget, category, savings goal
    providers/     State and dashboard orchestration
    screens/       Dashboard, activity, budgets, goals, analytics, settings
    services/      SMS parsing/tracking, database, security, export
    widgets/       Shared UI components
  android/         Android platform project
  pubspec.yaml     Flutter dependencies
docs/              README banner and screenshots
```

## Contributing

Have a reproducible SMS parsing issue? Use a fictional or carefully redacted example when reporting it; never post real phone numbers, transaction IDs or financial details.

[Report an issue](https://github.com/elorm-ye/Budget-Boss/issues) · [Open a pull request](https://github.com/elorm-ye/Budget-Boss/pulls)

<div align="center">

**Built for Ghana. Your money, your rules.**

</div>

<div align="center">

# Budget Boss

**Zero-effort personal finance tracking for Ghanaians**

Automatically parse MTN MoMo, Vodafone Cash, and AirtelTigo Money SMS notifications into a clean financial dashboard — no manual entry required.

[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?style=for-the-badge&logo=flutter&logoColor=white)](https://flutter.dev)
[![Dart](https://img.shields.io/badge/Dart-3.x-0175C2?style=for-the-badge&logo=dart&logoColor=white)](https://dart.dev)
[![License](https://img.shields.io/badge/License-MIT-green?style=for-the-badge)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20iOS-lightgrey?style=for-the-badge)](https://flutter.dev)
[![PRs Welcome](https://img.shields.io/badge/PRs-Welcome-brightgreen?style=for-the-badge)](CONTRIBUTING.md)

<br/>

![Budget Boss Banner](assets/banner.png)

</div>

---

## Table of Contents

- [Overview](#overview)
- [Features](#features)
- [Screenshots](#screenshots)
- [Tech Stack](#tech-stack)
- [Architecture](#architecture)
- [Getting Started](#getting-started)
- [SMS Parsing](#sms-parsing)
- [Data Models](#data-models)
- [Project Structure](#project-structure)
- [Testing](#testing)
- [Performance Targets](#performance-targets)
- [Roadmap](#roadmap)
- [Contributing](#contributing)
- [License](#license)

---

## Overview

**Budget Boss** is an offline-first Flutter mobile app built for the Ghanaian market. It reads incoming Mobile Money SMS notifications from MTN MoMo, Vodafone Cash, and AirtelTigo Money, automatically categorizes each transaction, and gives you a real-time view of your spending, budgets, and savings goals — all without typing a single cedis amount manually.

> **Key Differentiator:** Your finances track themselves. Just spend, and Budget Boss does the rest.

---

## Features

### Automatic SMS Parsing
- Real-time parsing of incoming MoMo SMS on arrival
- Batch import of historical SMS on first setup
- Supports all three major Ghanaian MoMo providers
- Handles multiple SMS formats and edge cases
- Duplicate detection and smart merging

### Transaction Management
- Auto-categorization (Food, Transport, Utilities, Airtime, Entertainment, Shopping, and more)
- Manual category creation and editing
- Search, filter, and sort transactions
- Add notes, tags, and receipt photos to any transaction
- Daily / weekly / monthly views
- Export to CSV or PDF

### Budget System
- Create budgets per category (weekly or monthly periods)
- Visual progress bars for at-a-glance budget health
- Smart alerts at 80%, 90%, and 100% of spending limits
- Budget rollover options
- Budget vs. actual comparison charts

### Savings Goals
- Set multiple savings goals with target amounts and deadlines
- Automated savings rules (e.g., "Save 10% of all income received")
- Manual contributions to any goal
- Goal milestone tracking (25%, 50%, 75%, 100%)
- Recurring and one-time goal types
- Priority ranking across goals

### Analytics and Insights
- Spending breakdown by category (pie and bar charts)
- Income vs. expenses trend lines
- Month-over-month comparisons
- Top merchants at a glance
- Financial health score
- Smart insights (e.g., "You spent 30% more on food this month")

### Security and Privacy
- 100% offline-first — your data never leaves your device by default
- Optional encrypted cloud backup
- Biometric authentication (fingerprint / face ID)
- PIN / pattern lock
- Compliant with Ghana's Data Protection Act

---

## Screenshots

> Screenshots will be added when UI is finalized.

| Dashboard | Transactions | Budgets | Goals | Analytics |
|-----------|--------------|---------|-------|-----------|
| ![Dashboard](assets/screenshots/dashboard.png) | ![Transactions](assets/screenshots/transactions.png) | ![Budgets](assets/screenshots/budgets.png) | ![Goals](assets/screenshots/goals.png) | ![Analytics](assets/screenshots/analytics.png) |

---

## Tech Stack

| Layer | Technology |
|---|---|
| Language | Dart 3.x |
| Framework | Flutter 3.x |
| State Management | Riverpod / Bloc |
| Local Database | Drift (SQLite) |
| Background Tasks | flutter_workmanager |
| Charts | fl_chart |
| SMS Reading | telephony / flutter_sms_inbox |
| Notifications | flutter_local_notifications |
| Authentication | local_auth (biometrics) |
| File Export | pdf / csv packages |

---

## Architecture

Budget Boss follows **Clean Architecture** with an **MVVM** presentation layer.

```
+------------------------------------------+
|           Presentation Layer             |
|   Screens -> ViewModels -> UI Widgets    |
+------------------------------------------+
|              Domain Layer                |
|  Use Cases -> Entities -> Repositories  |
+------------------------------------------+
|               Data Layer                 |
|  SMS Parser | Local DB | File Storage   |
+------------------------------------------+
```

### Key Design Decisions

- **Offline-first:** Drift (SQLite) is the single source of truth.
- **Background SMS monitoring:** WorkManager ensures parsing continues when the app is closed.
- **Rule-based categorization:** Fast, no-internet-required categorization engine.
- **Stream-based UI:** Real-time UI updates via Dart streams from the database.

---

## Getting Started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) `>=3.0.0`
- Dart `>=3.0.0`
- Android Studio or VS Code with the Flutter extension
- Android device or emulator running **API 26+** (Android 8.0+)
- For iOS: Xcode with an iOS 18+ simulator or device

### Installation

```bash
# 1. Clone the repository
git clone https://github.com/your-org/budget-boss.git
cd budget-boss

# 2. Install dependencies
flutter pub get

# 3. Generate code (Drift, Riverpod, etc.)
dart run build_runner build --delete-conflicting-outputs

# 4. Run the app
flutter run
```

### Android Permissions

The following permissions are declared in `AndroidManifest.xml` and requested at runtime:

```xml
<uses-permission android:name="android.permission.READ_SMS" />
<uses-permission android:name="android.permission.RECEIVE_SMS" />
<uses-permission android:name="android.permission.CAMERA" />
<uses-permission android:name="android.permission.USE_BIOMETRIC" />
<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" />
```

> **Note:** `READ_SMS` and `RECEIVE_SMS` are sensitive permissions. The app prompts the user to grant them during onboarding and explains clearly why they are needed.

### iOS Note

SMS reading is **not supported on iOS** due to platform restrictions. iOS users can log transactions manually or use the CSV import feature.

---

## SMS Parsing

Budget Boss parses SMS from the following Ghanaian MoMo providers:

| Provider | Sender IDs |
|---|---|
| MTN MoMo | `MoMo`, `MTN`, `MTN-MoMo` |
| Vodafone Cash | `Vodafone`, `VodaCash` |
| AirtelTigo Money | `AirtelTigo`, `AirtelTigo Money` |

### Supported Transaction Types

| Type | Example SMS |
|---|---|
| Send Money | `You have sent GHS50.00 to 0241234567. New balance: GHS450.00` |
| Receive Money | `You have received GHS200.00 from 0201234567. New balance: GHS650.00` |
| Merchant Payment | `You have paid GHS35.50 to ShopRite. New balance: GHS614.50` |
| Airtime Purchase | `Airtime purchase of GHS5.00 successful. New balance: GHS609.50` |
| Cash Withdrawal | `Cash out of GHS100.00 at agent 12345. New balance: GHS509.50` |

### Parsing Logic

```dart
Transaction parseMoMoSMS(String body, String sender) {
  final type = body.contains('sent') || body.contains('paid')
      ? TransactionType.debit
      : TransactionType.credit;

  final amount  = extractAmount(body, r'GHS?\s*([\d,]+\.?\d*)');
  final balance = extractAmount(body, r'balance[:\s]+GHS?\s*([\d,]+\.?\d*)');
  final merchant = extractMerchant(body);

  return Transaction(
    type: type,
    amount: amount,
    balance: balance,
    merchant: merchant,
    category: autocategorize(merchant, amount),
    provider: detectProvider(sender),
    rawSMS: body,
    date: DateTime.now(),
  );
}
```

### Auto-Categorization Rules

| Category | Keywords / Signals |
|---|---|
| Shopping | ShopRite, Melcom, Accra Mall, Makola |
| Food and Dining | KFC, Papaye, Frankies, "restaurant", "chop bar" |
| Transport | Uber, Bolt, Yango, GPRTU, Metro Mass |
| Utilities | ECG, Ghana Water, Internet, DSTV, GoTV |
| Airtime and Data | "airtime", "bundle", "data", amounts <= GHS 50 |
| Transfers | Recipient is a phone number (no merchant name) |
| Withdrawals | "cash out", "agent" |

---

## Data Models

```dart
class Transaction {
  String id;
  double amount;
  TransactionType type;       // debit | credit
  String category;
  String merchant;
  DateTime date;
  double balance;
  MoMoProvider provider;      // mtn | vodafone | airteltigo
  String rawSMS;
  String? notes;
  bool isManual;
  double categoryConfidence;  // 0.0 - 1.0
}

class Budget {
  String id;
  String categoryId;
  double amount;
  BudgetPeriod period;        // weekly | monthly
  DateTime startDate;
  DateTime endDate;
  double spent;
  bool isActive;
}

class SavingsGoal {
  String id;
  String name;
  double targetAmount;
  double currentAmount;
  DateTime deadline;
  int priority;
  bool isRecurring;
  DateTime createdDate;
}

class Category {
  String id;
  String name;
  String icon;
  String color;               // hex
  String? parentId;
  bool isCustom;
}
```

---

## Project Structure

```
budget_boss/
├── lib/
│   ├── core/
│   │   ├── constants/        # App-wide constants, colors, strings
│   │   ├── errors/           # Failure types
│   │   └── utils/            # Date formatters, currency helpers
│   ├── data/
│   │   ├── database/         # Drift DB, DAOs, migrations
│   │   ├── parsers/          # SMS parsing engine
│   │   └── repositories/     # Concrete repository implementations
│   ├── domain/
│   │   ├── entities/         # Transaction, Budget, Goal, Category
│   │   ├── repositories/     # Abstract repository interfaces
│   │   └── usecases/         # Business logic use cases
│   └── presentation/
│       ├── dashboard/
│       ├── transactions/
│       ├── budgets/
│       ├── goals/
│       ├── analytics/
│       ├── settings/
│       └── onboarding/
├── test/
│   ├── unit/
│   │   └── parsers/          # SMS parsing unit tests
│   ├── integration/
│   └── widget/
├── android/
├── ios/
├── assets/
│   ├── icons/
│   └── screenshots/
└── pubspec.yaml
```

---

## Testing

```bash
# Run all tests
flutter test

# Run with coverage
flutter test --coverage

# Run SMS parser unit tests only
flutter test test/unit/parsers/

# Integration tests (requires a connected device)
flutter test integration_test/
```

### Coverage Targets

| Area | Target |
|---|---|
| SMS parsing accuracy | >= 95% |
| Database operations | >= 90% |
| Critical UI flows | >= 80% |
| Crash rate (production) | < 1% |

---

## Performance Targets

| Metric | Target |
|---|---|
| SMS parsing time | < 200ms |
| App cold start | < 2 seconds |
| Transaction list (1,000 items) | < 500ms |
| Chart rendering | < 1 second |
| Battery impact | Minimal (WorkManager optimized) |


## Contributing

Contributions are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) for the full guidelines.

```bash
# 1. Fork the repo and create your branch
git checkout -b feature/your-feature-name

# 2. Commit your changes with a descriptive message
git commit -m "feat: add AirtelTigo SMS format support"

# 3. Push and open a Pull Request
git push origin feature/your-feature-name
```

This project follows [Conventional Commits](https://www.conventionalcommits.org/) for commit messages.

---

## License

This project is licensed under the **MIT License** — see [LICENSE](LICENSE) for details.

---

## Acknowledgements

- Built for the Ghanaian MoMo ecosystem
- Inspired by the need for accessible personal finance tools in West Africa
- Powered by [Flutter](https://flutter.dev)

---

<div align="center">

[Report a Bug](https://github.com/your-org/budget-boss/issues) · [Request a Feature](https://github.com/your-org/budget-boss/issues) · [Join the Discussion](https://github.com/your-org/budget-boss/discussions)

</div>

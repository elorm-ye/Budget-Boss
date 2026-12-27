# Budget Boss local patch

Upstream: [another_telephony 0.4.1](https://pub.dev/packages/another_telephony/versions/0.4.1), MIT-licensed; original LICENSE retained. The app needs the receiving Android subscription ID for both foreground and background broadcasts. The upstream inbox query already supports the `sub_id` field, but its live broadcast map did not include it.

Local changes: forward the receiving subscription ID from Android's modern and legacy broadcast extras; reject conflicting, missing and invalid IDs as unknown; decode nullable `sub_id` safely in Dart. The application's selected-SIM policy rejects messages whose subscription ID is unknown. No new SMS sending behaviour is added.

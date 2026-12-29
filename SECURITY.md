# Reporting security issues

Use [private vulnerability reporting](https://github.com/elorm-ye/Budget-Boss/security/advisories/new) if GitHub offers it for this repository. If unavailable, ask the maintainer for a private contact channel in an issue without including technical details or personal data.

Include the installed version and build, Android version, impact, and steps using fictional records. Leave out real financial data, SMS, OTPs, PINs, keystores and signing credentials. Coordinate disclosure with the maintainer.

## Protecting your data

- Install updates from the [official releases](https://github.com/elorm-ye/Budget-Boss/releases) or the in-app updater. If Android reports an incompatible signer, keep the installed app and contact the maintainer.
- Avoid clearing storage or uninstalling the app. Android backup is disabled. Losing a device encryption key can make its data permanently inaccessible.
- Treat CSV and PDF exports as sensitive plaintext. Share only with trusted recipients. Revoking a share cannot erase copies saved elsewhere.
- SMS identification is heuristic. Verify unexpected activity with the wallet provider.

## Maintainers

Review [the v1.4.0 security notes](docs/security-v1.4.0.md) before approving an upgrade. Keep the permanent signing key outside Git and retain a protected offline backup. Restrict access to workflow changes, the signing secrets and certificate pin. If a credential is exposed, pause distribution and assess key rotation and installed-device compatibility before changing the signing identity.

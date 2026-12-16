# FelisNextPassw

![FelisNextPassw](icons/172x172/harbour-felisnextpassw.png)

A native Sailfish OS client for the [Nextcloud Passwords](https://apps.nextcloud.com/apps/passwords) app. Access and manage your existing online password vault without an Android client.

## Screenshots

<p>
  <img src="screenshots/passwords.png" alt="Password list and search" width="240">
  <img src="screenshots/password-details.png" alt="Password details with the password hidden" width="240">
  <img src="screenshots/settings.png" alt="Account and auto-lock settings" width="240">
</p>

Screenshots have been edited to anonymize account information; displayed records and addresses are illustrative.

## Features

- Browser-based Nextcloud Login Flow with app-password authentication.
- Six-digit PIN-protected local session, automatic and manual locking.
- Browse, search and sort passwords, folders, favorites and tags.
- Create and edit supported records, manage folders and tags, move items to trash, restore or permanently delete supported items.
- View and copy passwords, usernames, URLs and supported custom fields; reveal hidden values on demand.
- Local cryptographically random password generator with configurable length and character classes.
- Optional copy sound, native Sailfish gestures and a cover showing only lock state.
- English and Czech interface.

## Install via Harpoon

Open [Harpoon](https://github.com/JuhaniLehtimaeki/Harpoon), choose **Scan QR code** and scan the code below to add the application and receive future updates from GitHub Releases. Alternatively, add the [repository URL](https://github.com/MiPal666/FelisNextPassw) manually.

<img src="docs/harpoon-qr.svg" alt="Harpoon QR code for FelisNextPassw" width="222">

## Requirements and installation

A working HTTPS Nextcloud installation with the Passwords app enabled is required. Development and testing used a Jolla Phone 2026 with Sailfish OS 5.2 and the SailfishOS-5.1.0.11-aarch64 SDK target. Other architectures, OS versions and server configurations are not verified. Some shared or client-side-encrypted records cannot be edited; this is not a full replacement for all features of the web client.

Install an appropriate RPM from [GitHub Releases](https://github.com/MiPal666/FelisNextPassw/releases) or build from source. For manual installation, transfer the RPM to the phone and run `sudo rpm -Uvh /path/to/harbour-felisnextpassw.rpm` (or the supported root-access method on older Sailfish releases), replacing the path with the actual filename.

## Getting started

Enter the HTTPS address of your Nextcloud server, complete the login in the browser, return to the app and create a six-digit PIN. The local PIN protects the saved Nextcloud session; it does not change your Nextcloud password. Tap an account to see its details and use the copy controls. Settings provides background locking and optional copy feedback. Changes and deletions affect the server vault. Keep an independent backup of your Nextcloud Passwords data.

If a write is not confirmed, refresh and check the server before retrying. To disconnect, use **Revoke and sign out**. If revocation cannot be confirmed or you reset a forgotten PIN, manually revoke the corresponding app password in Nextcloud security settings. Uninstalling the client alone is not a server-side revocation or a guaranteed local secure erase.

## Build from source

```sh
git clone https://github.com/MiPal666/FelisNextPassw.git
cd FelisNextPassw
sfdk -c target=SailfishOS-5.1.0.11-aarch64 -c no-fix-version build
```

Requires the Sailfish SDK, Qt 5 (Core, GUI, QML, Quick, DBus, Network), Sailfish Silica, Sailfish Secrets and QtMultimedia QML runtime. The RPM build compiles the vendored libsodium archive statically, without downloading it at build time. The package is generated under `RPMS/`.

For host-side source and UI wiring checks (Python 3 and Node.js):

```sh
python3 -m unittest discover -s tests -p 'test_*.py'
for test in tests/*.js; do node "$test" || break; done
```

For the maintenance-specific native Qt fixtures, run `sh tests/run_maintenance_host.sh` with Qt 5 Core/Network development headers, a C++ compiler, Python 3 and OpenSSL CLI. See [maintenance QA](tests/MAINTENANCE-1.0.1.md) for device test results and isolated fault-injection instructions.

These checks are not a substitute for real device or server tests. See [SECURITY-NOTES.md](SECURITY-NOTES.md) for security design, verification and known limitations.

## Privacy and license

See [PRIVACY.md](PRIVACY.md) and [SECURITY.md](SECURITY.md).

Created by Michal with the assistance of Klára (AI). Licensed under [GPL-3.0-or-later](LICENSE); bundled libsodium is licensed under [ISC](LICENSE.libsodium). This is an independent community client, not an official Nextcloud product.

Part of the [Felis application family](https://apps.feliscatus.cz).

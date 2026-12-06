# FelisNextPassw – Security Notes

## Credential storage

- Nextcloud application passwords are stored using Sailfish Secrets.
- Credentials are additionally encrypted using XChaCha20-Poly1305.
- PIN-based key derivation uses Argon2id with 64 MiB of
  memory and 3 iterations.
- Random salt, nonce and a 256-bit pepper are used.
- Legacy credentials are removed only after verification
  of the newly stored encrypted payload.
- Application configuration does not contain passwords
  or authentication tokens.

## Application protection

- A six-digit PIN is required to unlock stored credentials.
- Incorrect PIN attempts introduce increasing delays,
  from 2 to 60 seconds.
- Failed attempts and retry deadlines persist across restarts.
- Device locking and configurable background locking
  protect the unlocked vault.
- Plaintext credentials are discarded when locking.
- Transitional login and storage states are protected.
- Clipboard contents copied by the app are cleared after 30 seconds,
  manual locking, screen-off, device locking, sign-out or normal exit,
  provided the current contents still match. Ordinary background locking
  deliberately preserves the remainder of the 30-second copy window to
  allow pasting into another app. If device monitoring is unavailable,
  background transitions clear the clipboard and lock immediately.
- Optional copy sounds carry no credential data and the audio player is
  created only upon a successful copy with sound feedback enabled.

## Network security

- Only HTTPS Nextcloud endpoints are accepted.
- Standard Qt TLS certificate verification is used.
- Automatic HTTP redirects are disabled for native requests.
- Authenticated requests are restricted to the configured origin.
- Native network requests disable cookie handling
  and response caching.

## Known limitations

- Secure memory erasure is best effort. Qt, QML, JSON,
  network libraries and system services may retain copies.
- A six-digit PIN has limited entropy.
- The pepper is stored alongside the encrypted envelope.
- Application retry delays do not prevent offline PIN
  guessing if the complete decrypted envelope is obtained.
- Retry deadlines rely on the system clock and local settings.
- Root access, compromised operating systems and malicious
  keyboards are outside the application's security guarantees.
- External clipboard history may retain copied values.
- Network interruptions or interrupted login operations
  may leave valid application passwords on the server.
- Forgotten PIN recovery requires manual revocation
  of the application password in Nextcloud.
- The login polling token may remain in memory until
  authentication completes or times out.
- Server-side security and availability remain the
  responsibility of the Nextcloud administrator.

## Security validation

Development includes source code review and practical
testing on Sailfish OS with a dedicated test account.

This is not an independent security audit or certification.
Regression testing of version 0.10-4 completed with seven
successful tests and one partially verified test.

Locking during the exact secure-storage write interval was
reviewed in source code but not reproduced in practical testing.
TLS rejection causes and cross-origin redirect handling were
not independently verified in controlled runtime tests.

General Nextcloud account support is enabled in version 0.10-5.

## Pre-release follow-up (0.10-13) and release 1.0.0

The maintainer reported successful on-device checks of background lock and
clipboard lifetime, editor gestures, version visibility, optional copy sounds
(including Bluetooth playback), and the cover and icon. The gesture change
removes only the keyboard-visibility restriction; existing operation guards
remain. The cover displays an icon and lock state, not vault contents.

The clipboard change deliberately leaves copied data available briefly after
background locking. Qt and system clipboard memory erasure is best effort;
forced termination and suspend may prevent a timer or cleanup from running.
The comparison is by value, not clipboard ownership.

Release 1.0.0-1 carries the reviewed 0.10-13 implementation forward with
updated version identifiers and publication documentation. No security
mechanisms were changed in this release preparation step.

The previously noted controlled TLS and exact secure-storage-write timing
checks remain incomplete. The app is an online client: the local PIN protects
saved login credentials, not an independent offline copy of the server vault.

Vendored libsodium 1.0.22 stable source SHA-256:
`648073d4c7dc1b174e8aab32b40ae35a2136ef0b6b4ac69f627bd1f84feb4138`.
This matches the archive verified by the maintainer for FelisAuth. Both the
archive and its original signature are included. Verify the local file using
Minisign and the upstream public key from https://doc.libsodium.org/installation:

```sh
minisign -Vm third_party/libsodium-1.0.22-stable.tar.gz -x third_party/libsodium-1.0.22-stable.tar.gz.minisig -P RWQf6LRCGA9i53mlYecO4IzT51TGPpvWucNSCh1CBM0QTaLn73Y7GFO3
```

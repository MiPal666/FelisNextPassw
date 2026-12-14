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


## Maintenance 1.0.1 – candidate verification (2026-12-14)

- PASS-01/02: charge and persist the attempt before PIN decryption; renew the
  full delay on incorrect PIN; require successful persistence of the reset
  before restoring a session. An error clears application-held credentials
  and returns to a retryable secure-storage error state. The settings keys,
  PIN envelope format, credential IDs, libsodium and crypto domain are unchanged.
- PASS-03: read native network replies incrementally, up to 256 KiB for
  login/poll/OCS and 32 MiB for each Passwords API response. Oversized replies
  are discarded and never parsed; existing API failure handling remains active.
  The Qt read buffer is requested at 64 KiB, not a hard process-memory limit.
  This does not bound aggregate record data, Qt's internal allocations or
  every possible transport/parser resource-exhaustion issue.
- PASS-04: existing HTTPS/origin and no-redirect policies are shared with
  the new loopback fixture. The app still uses the platform's trust store
  and standard Qt certificate verification. Browser login navigation is
  separate from native API requests.
- PASS-05: existing lock/store/read-back transition is unchanged except for
  the PIN persistence gate. An isolated generated QA executable uses a
  random synthetic Secrets ID and temporary preferences. Device runtime test
  passed with an active StoreSecretRequest, verified read-back, final locked
  state and successful synthetic record removal. Other interleavings remain
  outside the coverage of this test.
- PASS-06: libsodium 1.0.22 is retained. The vendored source and signature
  are unchanged. Upstream stable archives can be refreshed without a version
  change; the pinned archive should be identified by hash, not version alone.
  SUSE advisory SUSE-SU-2026:4368-1 documents the fixes for CVE-2025-15444
  and CVE-2025-69277 in the 1.0.21 update.
  Qt CVE-2026-116337 (HTTP response resource consumption, advisory updated
  2026-12-11) and CVE-2025-14575 (local CA search path under particular
  system conditions) are relevant dependency review items. The application
  response cap is not a fix for the Qt CVE. Sailfish 5.2.0.22 release notes
  confirm a CA certificate update following the eMudhra incident.
  Device RPM versions were recorded below; downstream patches remain unverified.
  No claim of a vulnerability-free dependency stack is made.

Sources:
- https://www.suse.com/support/update/announcement/2026/suse-su-20264368-1/
- https://www.qt.io/blog/security-issue-cve-2026-116337
- https://www.qt.io/blog/security-advisory-untrusted-search-path-vulnerability-in-openssl
- https://forum.sailfishos.org/t/release-notes-finlayson-5-2-0-22/35632
- https://openssl-library.org/news/vulnerabilities/

Host and device candidate test results, including the three isolated PIN
persistence failures and successful in-place rollback, are recorded in
`tests/MAINTENANCE-1.0.1.md`. No production credentials should be used in
fault-injection, certificate, redirect, reset or storage-write tests.
The final 1.0.1-1 build and five smoke checks passed on the maintainer's Jolla.
Publication remains subject to maintainer approval.

### Device dependency inventory (2026-12-14)

Maintainer reports Sailfish OS 5.2.0.22, aarch64:

- Qt Core/Network: `5.6.3+git60-1.19.6.jolla`.
- Qt Declarative: `5.6.3+git28-1.9.3.jolla`.
- Sailfish Secrets daemon/plugins: `0.2.44-1.14.3.jolla`.
- OpenSSL 3: `3.5.7+git1-1.15.1.jolla`; compatibility OpenSSL 1.1:
  `1.1.1w+git1-1.1.3.jolla`.
- CA certificates: `2025.2.80_v9.0.304-1.9.1.jolla`.
- `ldd` on the installed 1.0.0-1 executable resolves both `libssl.so.1.1`
  and `libcrypto.so.1.1` in its dependency closure. This does not identify
  the immediate consumer or prove which TLS backend is used at runtime.
- RPM changelogs report OpenSSL 3.5.7 upgrade on 2026-06-10 and 1.1.1w
  upgrade on 2025-02-07; no subsequent security backports are established
  by the supplied output. OpenSSL 1.1.1 reached upstream public EOL on
  2023-09-11. The downstream Qt and OpenSSL patch status remains unresolved.

These are inherited platform risks, not newly introduced application
regressions. Keep the platform unchanged for the maintenance candidate;
this is not a statement that all system vulnerabilities are fixed.

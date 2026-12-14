# FelisNextPassw 1.0.1 – maintenance QA

Candidate only. Do not merge, tag or publish before the maintainer approves
the results. The production 1.0.0-1 RPM and credentials remain the rollback
baseline. No test below requires a real Nextcloud password or app password.

## 1. Host checks

From the maintenance checkout on Linux:

```sh
sh tests/run_maintenance_host.sh
```

Requirements: Python 3, OpenSSL CLI, a C++11 compiler, pkg-config, Qt 5 Core
and Network development headers. This runs the source-level PIN and
maintenance guards, nine synthetic QNetworkReply cases and a real loopback
HTTPS fixture using the same request policy and reply reader as the app.
The fixture creates a disposable CA and server certificate in a temporary
directory, never installs a trust anchor, and uses a dummy Authorization
header. It tests a valid certificate, an unknown CA, hostname mismatch,
301/302/307/308 redirects to HTTP, another HTTPS origin and the same origin,
and chunked replies at and above the limit. The server verifies that no
redirect sink receives a request. The fixture tests native requests, not
external browser navigation. Host Qt results do not establish device Qt
behavior. Run existing source, crypto and functional regression tests too.

### Native device network fixture

Build `tests/networkpolicy-device.pro` with the Sailfish aarch64 SDK.
On the desktop, generate disposable certificates with
`python3 tests/run_network_fixture.py --prepare CERT_DIR`.
Transfer the native binary, Python runner and CERT_DIR to a private device
directory; execute `python3 run_network_fixture.py ./test_networkpolicy --cert-dir certs`
with the actual transferred directory name. No system trust changes needed.

## 2. Device package inventory (read-only)

```sh
rpm -qa | grep -Ei '^(qt5-qt(base|declarative)|openssl|lib(ssl|crypto)|sailfishsecrets|ca-certificates)'
```

Review actual linked libraries and downstream security patches; a version
string alone cannot establish patch status. If the device is not patched for
an applicable Qt/OpenSSL vulnerability, document it as a platform issue.
Do not replace OS libraries as part of this app maintenance.

## 3. PASS-05 isolated Secrets test (device)

Generate a separate non-installable QA program from the candidate sources:

```sh
python3 tests/prepare_secrets_lock_fixture.py tests/build/secrets-lock-fixture
```

The generator refuses unexpected source anchors or production storage IDs.
It replaces the settings path with a private temporary directory and the
Secrets names with a per-run random QA namespace. The normal application
sources, installed package, existing PIN and credentials are untouched.
The generated program uses the real Controller write, lock and verification
paths and a synthetic encrypted login. It calls lockNow immediately after
an active StoreSecretRequest, then verifies that plaintext was cleared, the
stored payload was verified, and the controller returned to locked state
without publishing a vault or starting an API request.

Build the generated .pro with the same Sailfish aarch64 SDK and the
architecture-matching bundled static libsodium used by the app. In the
SDK build environment, pass the absolute path to the already built
src/libsodium directory as qmake variable SODIUM_DIR:

```sh
qmake secrets-lock-fixture.pro SODIUM_DIR=/absolute/path/to/target/src/libsodium && make
```

Deploy only the separate harbour-felisnextpassw-qa executable, not an RPM
replacement, and run it as the ordinary user in an unlocked GUI session.
Successful completion removes only the random synthetic record. Exit 2
means inconclusive (e.g. the request completed synchronously or timed out).
A failed cleanup or interrupted run may leave an encrypted synthetic QA
record under the printed random suffix; never delete a production ID to
recover it. This fixture exercises the actual lock handler during a real
pending Secrets operation; it does not simulate the physical MCE signal or
claim to cover every asynchronous interleaving.

### Isolated PIN persistence failure fixture

Generate with `python3 tests/prepare_pin_fault_fixture.py tests/build/pin-fault-fixture`.
Compile the generated pin-fault-fixture.pro with the same SDK and SODIUM_DIR
as above. Run only the standalone harbour-felisnextpassw-pin-qa as an ordinary
user. It uses synthetic credentials, private temporary settings, a deliberately
invalid path for selected QSettings writes, and a synthetic foreground
condition. It tests failure before decryption, after a wrong PIN and during
reset after the correct PIN. It does not call production Secrets operations.

## 4. Candidate installation and regression

Before updating, retain the exact 1.0.0-1 RPM, verify its hash and ensure the
working test account can be restored. An in-place RPM upgrade must preserve
the existing owner identity and Secrets records; do not uninstall, reset
the vault, delete config files or revoke production app passwords.
Candidate and old RPM use unchanged Secrets IDs, PIN envelope and settings
keys, so no credential-format migration is needed. Roll back by reinstalling
the verified original RPM, not by deleting Secrets or preferences.

Run individual practical checks in this order, with the maintainer recording
each result before moving to the next:

- Candidate starts, existing credentials unlock, refresh displays records.
- Lock, background/screen lock, correct PIN and restart.
- Synthetic wrong PIN delay and restart persistence; storage failure and
  successful-reset failure injection only in an isolated test environment.
- Ordinary read/copy and a disposable test record for write/read-back;
  never perform destructive operations on real passwords.
- Device-native TLS and redirect fixture using synthetic data; host fixture
  alone is insufficient to mark the Sailfish runtime as verified.
- Isolated active Secrets write lock fixture.
- Rollback using the saved RPM, confirm unchanged credentials; reinstall
  candidate only after approval.

## Results

Source review and fixture preparation: completed.
Host compilation and runtime execution: PASS (maintainer, 2026-12-14,
openSUSE Tumbleweed, candidate commit `1b4d823`). Both Qt test executables
compiled; 6 PIN wiring checks, 5 maintenance wiring checks and 9 synthetic
bounded-reply scenarios passed. The native loopback HTTPS/redirect/chunked
fixture passed, including the server-side assertion that no redirect target
or rejected TLS endpoint received the dummy Authorization header. These
results do not verify device Qt or runtime PIN persistence fault injection.
Sailfish aarch64 compilation: PASS (maintainer, 2026-12-14).
Candidate RPM: `harbour-felisnextpassw-1.0.1-0.1.aarch64.rpm`, SHA-256
`23a0fb71bd390aff9ef48a4f1559d1bf08e90b186266867c5f1b2d6582fcbbd0`.
Original rollback RPM SHA-256:
`ae56ef9e96b8bbcbef0606d4004200581970a199fc6a06aa14c627645e28aee7`.
Candidate RPM metadata and file list inspected; no installation scripts.
Maintainer reports 27/27 practical checks passed on Jolla (2026-12-14):

- Test 1 (5/5): in-place update, startup, existing PIN and credentials,
  vault refresh and version display.
- Test 2 (5/5): manual lock, device lock, background timeout, restart,
  and vault loading after unlock.
- Test 3 (9/9): incorrect PIN delays 2/4/8/16 seconds, attempt counter
  survives restart, correct PIN resets the next failure delay to 2 seconds.
- Test 4 (8/8): refresh, search/detail, clipboard, synthetic record creation,
  update/read-back, trash, restore and removal.

Device-native TLS/response fixture: PASS (maintainer, 2026-12-14, Jolla,
Qt 5.6.3+git60; SDK aarch64 binary and desktop-generated disposable CA).
Python fixture printed the final server-side PASS; subprocess.run(check=True)
requires successful completion of the native C++ checks before that line.
The qInfo success line was not visible on the device. Valid TLS, unknown CA,
wrong hostname, all 12 redirect cases and exact/over-limit chunked responses
passed; no rejected endpoint or redirect sink received a request.
PASS-05 isolated Secrets fixture: PASS (maintainer, 2026-12-14, Jolla).
The aarch64 QA executable reported an active StoreSecretRequest when lockNow
was invoked, immediate token clearing, final state locked with stored=true,
verified storage, no restored session and successful synthetic record removal.
Exit code 0. No production credential record was used. This does not cover
all asynchronous interleavings or physical MCE signal delivery.
PASS-01/02 isolated PIN persistence fault injection: PASS (3/3, maintainer,
2026-12-14, Jolla, aarch64). The generated QA uses synthetic credentials,
real QSettings with a deliberately invalid path, and counts decryption calls.
Case 1: initial persistence failure, readError, 1 write attempt, 0 decryptions.
Case 2: wrong PIN follow-up persistence failure, readError, 2 writes, 1 decryption.
Case 3: correct PIN reset persistence failure, readError, 2 writes, 1 decryption;
expected reset warning. All state, secret clearing and persisted counter
assertions passed. Exit code 0. No production settings or Secrets record used.
Rollback: PASS (6/6, maintainer, 2026-12-14, Jolla). The maintainer
confirmed in-place downgrade to the retained 1.0.0-1 RPM, startup, existing
PIN and vault access, original version display and no new login/PIN setup.
Device remains on 1.0.0-1 pending approval of the release candidate.
Downstream dependency backports: unresolved platform risk.
Final 1.0.1-1 build and smoke test: PASS (maintainer, 2026-12-14).
Final build includes version identifiers and the cosmetic PIN-entry change
(commit `66ad54d`): hide the version label while preserving its space; About
retains the version. Maintainer confirmed 5/5 final checks: entry layout,
original PIN, vault load/refresh, lock/unlock and About version 1.0.1-1.
Final RPM: `harbour-felisnextpassw-1.0.1-1.aarch64.rpm`.
Maintainer-reported SHA-256:
`b8d771f27201569aa9aac1891e7008537af99653a87df39d31f3a58a617ace98`.
Publication awaits maintainer approval.
No final security certification is implied.

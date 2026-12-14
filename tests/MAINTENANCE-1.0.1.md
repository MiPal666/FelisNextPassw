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
Sailfish compilation, practical tests, PIN persistence fault injection,
Secrets fixture, dependency backports and rollback: pending.
No final security certification is implied.

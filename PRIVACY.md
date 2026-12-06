# Privacy policy

FelisNextPassw is an independent online client for the user's Nextcloud Passwords server. The app does not operate a separate cloud service or include advertising, analytics or telemetry code.

## Data and network access

Native HTTPS requests communicate with the configured server to authenticate, read and manage vault records and revoke application passwords. They use standard Qt certificate validation, disable automatic redirects, and restrict authenticated requests to the configured HTTPS origin. Browser-based login and links explicitly opened by the user are handled by external applications under their own privacy policies.

The server stores the password vault. The client handles records and session credentials in memory while connected; it does not implement a persistent offline password database. Saved session data (server URL, login name and app password) is protected by PIN-based authenticated encryption and Sailfish Secrets. Local settings store preferences and PIN retry state, not the app password. Memory clearing is best effort.

## Permissions

- Internet: Nextcloud authentication and Passwords API requests.
- Secrets: encrypted local session storage.
- Audio: optional copy feedback using a system sound.

## Clipboard and diagnostics

Copied values remain available briefly for pasting. The client attempts to clear matching clipboard contents after 30 seconds, on manual locking, screen-off, device locking, sign-out or normal exit. Ordinary background locking preserves the remaining copy window. Other applications and clipboard history may retain copies. Diagnostic warnings are limited to local settings failures and sanitized HTTP/API error identifiers; the code does not intentionally log passwords or tokens.

## Removing access

Use Revoke and sign out to revoke the Nextcloud app password and remove local session storage. If revocation fails or the PIN is forgotten, revoke the app password manually through Nextcloud security settings. Server-side records, backups and logs remain under the control of the server administrator. Uninstalling is not a substitute for revoking credentials.

See [SECURITY-NOTES.md](SECURITY-NOTES.md) for limitations.

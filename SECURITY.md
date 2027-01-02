# Security Policy

## Core Security Philosophy

MihrabHub's primary security model is **attack-surface and third-party dependency minimization**, not unnecessary cryptographic complexity for show:

- **Offline-first & local computation:** Prayer times, calendars, Quran, Adhkar, and Zakat calculations run locally on the device.
- **No accounts, no ads, no analytics/telemetry:** There is no central user database to breach.
- **No third-party cloud sync intermediaries:** Device pairing communicates directly over the local network instead of storing user records on external cloud folders.

## Implemented Protections

- **Local Device Sync (`mihrab-core` / `sync_contract.rs`):** Direct LAN transport with pinned TLS certificate verification, expiring pairing codes, protocol version checks, and a strict allowlist of 5 synchronizable categories (educational channels, reminders, Quran Wird, selected settings, and permission-dependent location). **Financial records are explicitly excluded from sync.**
- **Zakat Money Log (`zakat_log.dart` / `MihrabVault.kt`):**
  - Inside the app, the log is stored in Android's private app sandbox, gated behind device lock/biometrics, with screenshots and recent-apps previews blocked (`FLAG_SECURE`).
  - When exported as a CSV file outside the app sandbox, the file is encrypted with a user password using `AES-256-GCM` (key derived via `PBKDF2-HMAC-SHA256`, 210,000 iterations, random 128-bit salt and 96-bit IV). Log-file passwords are protected via `AndroidKeyStore`.
- **Secrets & Backup Exclusions (`mihrab_backup_rules.xml` / `mihrab_data_extraction_rules.xml`):** Sync state, optional Nabra AI API keys, and vault keys are excluded from ordinary backups and device transfers.
- **Network & File Integrity:** External requests use HTTPS against an explicit allowlist of domains. Static downloaded recitation files are verified with `SHA-256` checksums before saving. *(Dynamic/frequently updated books or excerpts rely on HTTPS transport rather than hardcoded file hashes.)*

## Reporting a Vulnerability

If you discover a security issue in Mihrab or any MihrabHub repository:

- Email: **security@mihrabhub.com** (please encrypt sensitive vulnerability reports using our PGP public key from [security-pgp-key.asc](./security-pgp-key.asc)).
- Or use the in-app **Report** screen and select **Technical Bug**.

Please avoid posting sensitive exploit details in public issues until we have reviewed and addressed the report.

### Encrypting Your Report with PGP

Download the public key from [security-pgp-key.asc](./security-pgp-key.asc) and verify its fingerprint before encrypting:

- **Fingerprint:** `37A6 D1BE 8BA3 16C9 4E4E E456 78EA 6A14 7C75 446A` (`37A6D1BE8BA316C94E4EE45678EA6A147C75446A`)

```bash
# Import the MihrabHub Security public key
gpg --import security-pgp-key.asc

# Verify the fingerprint
gpg --fingerprint security@mihrabhub.com

# Encrypt a report file in ASCII-armored format
gpg --encrypt --armor -r security@mihrabhub.com report.txt
```

Then attach `report.txt.asc` or paste its contents into your email.

# Policy of Privacy — Soora VIP Contracting

This document is a template. Fill in the fields specific to your
organisation before releasing the application.

## What data we collect / store
- **Contract information**: number, title, parties, amounts, dates. Stored in
  local SQLite database.
- **Payments and receipts**: linked to a contract, stored locally.
- **Photos and GPS location**: attached to field reports; stored as BLOB in
  SQLite, optionally encrypted at rest.
- **User preferences**: language, theme, backup password; persisted via
  `shared_preferences`.
- **Backup files**: password‑encrypted archives (AES‑256‑GCM) exported by the
  user.

## How we use data
- All data is used exclusively for the contract‑management functions of the
  application.
- No data is sent to third parties except when the user activates the
  optional server‑sync feature; in that case only the selected contract data and
  field‑report payloads are transmitted over TLS.

## User rights
- Users may export a full encrypted backup at any time.
- Users may delete local data via the in‑app maintenance screen.
- The application does not track users across sessions unless the user signs in
  with a server account (opt‑in).

## Children
- The application is not intended for children under 13. No knowingly collected
  data from that age group.

## Changes to this policy
Updates will be posted inside the application and communicated via the support
channel. Users are encouraged to review this page periodically.

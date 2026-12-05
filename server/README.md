# Soora portal server (API v1)

Transactional SQLite backend for multi-device portal and field synchronization.
The Flutter app keeps its own offline SQLite database; this server is the shared
source of truth for account data.

## Run

```bash
cd server
dart pub get
export SOORA_TOKEN_SECRET='<at-least-32-random-characters>'
export SOORA_DB_PATH='/var/lib/soora/portal.sqlite'
dart run bin/server.dart
```

Environment:

| Variable | Required | Meaning |
| --- | --- | --- |
| `SOORA_TOKEN_SECRET` | always | HMAC pepper for bearer tokens (>=32 chars) |
| `SOORA_DB_PATH` | production | SQLite file path; parent directory is created |
| `SOORA_ENV` | no | `production` requires TLS and an explicit DB path |
| `TLS_CERT` / `TLS_KEY` | production | PEM certificate chain and private key |
| `PORT` | no | default `8080` |
| `SOORA_ALLOW_REGISTRATION` | no | `true` enables public `CLIENT` self-registration |
| `SOORA_BACKUP_DIR` | no | enables the authenticated admin backup endpoint |

Never commit secrets; provide them through the service manager or environment.

## API

All authenticated endpoints expect `Authorization: Bearer <token>`.

- `GET /health`
- `POST /api/v1/auth/login` — `{company_id, username, password, device_id}`
- `POST /api/v1/auth/logout`
- `GET /api/v1/me`
- `GET /api/v1/contracts`
- `POST /api/v1/sync/push` — `{company_id, device_id, records[]}`
- `GET /api/v1/sync/pull?company_id=&since=`
- `GET /api/v1/audit`
- `POST /api/v1/users/{id}/status` — `{status}`
- `POST /api/v1/admin/backup`

Legacy paths `/auth/login`, `/auth/register`, `/contracts`,
`/sync/field-report` and `/sync/pending` remain for older clients.

## Backup and restore

Backups use SQLite `VACUUM INTO` while the service is running. Restore is an
offline operation: stop the service, verify the candidate with
`PRAGMA integrity_check` and `PRAGMA user_version`, then replace the live file.
`ServerDatabase.restoreFrom(source, livePath)` performs those checks and keeps a
`.pre-restore` rollback copy.

## Tests

```bash
dart analyze
dart test
dart run tool/smoke_test.dart
```

The tests use an in-memory SQLite database and a temporary directory; they do
not require network access or production credentials.

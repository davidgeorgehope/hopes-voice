# Hope's Voice backend

FastAPI service that serves the caregiver board API and generates PECS-style card assets.

- **Pictures** — xAI image generation (Grok models, 1:1, no text in the image)
- **Spoken audio** — xAI TTS (Eve voice MP3)

The iOS and Android apps only play and cache these assets. They never call xAI and never hold a key. All AI stays in this process.

The public API contract is in [`docs/CONTRACT.md`](../docs/CONTRACT.md). The production hostname is `https://hopesvoice.davidgeorgehope.com`. The host may take a few minutes to go live after DNS or infra changes.

## Setup

```bash
cd backend
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
```

Required environment variable (name only; never commit the value):

```bash
export XAI_API_KEY=...
```

See `.env.example`. Self-hosters bring their own xAI key. An optional local fallback file is `~/.config/xai/credentials.env` containing a `XAI_API_KEY=` line; prefer the environment variable.

Generated assets are written under `backend/data/` (gitignored). Do not commit that directory.

## Run

```bash
cd backend
source .venv/bin/activate
export XAI_API_KEY=...
uvicorn app.main:app --host 0.0.0.0 --port 8080
```

Health check: `curl -sS http://127.0.0.1:8080/health`

### Example: create an ice cream card

```bash
curl -sS -X POST http://127.0.0.1:8080/v1/cards \
  -H 'Content-Type: application/json' \
  -d '{"word":"ice cream"}'
```

### One-shot without the server

```bash
cd backend
source .venv/bin/activate
export XAI_API_KEY=...
python scripts/generate_card.py "ice cream"
```

## Endpoints

| Method | Path | Description |
|--------|------|-------------|
| GET | `/health` | `{ "ok": true }` |
| GET | `/v1/board` | Ordered root board (words + folders) |
| POST | `/v1/cards` | Generate image + TTS; optional `folder_id` |
| GET | `/v1/cards` | Flat word-card list |
| GET | `/v1/cards/{slug}` | Card metadata |
| DELETE | `/v1/cards/{slug}` | Take word off this install's board (library kept) |
| POST | `/v1/folders` | Create folder stub |
| DELETE | `/v1/folders/{slug}` | Delete folder (children move to root) |
| GET | `/assets/{slug}/image.png` | Static image |
| GET | `/assets/{slug}/audio.mp3` | Static audio |
| GET | `/system/folder.png` | Static folder icon |

| GET | `/privacy`, `/support` | Public HTML pages |
| GET | `/v1/admin/usage` | Admin token: daily xAI calls and cache hits |

Every request from the apps carries `X-Install-ID`; writes without it get `401`. See `docs/CONTRACT.md` for JSON shapes and the install-ID rules.

### Limits (environment, optional)

| Variable | Default | Meaning |
|---|---|---|
| `HOPESVOICE_IMAGE_DAILY_CAP` | 40 | New pictures per UTC day, everyone together |
| `HOPESVOICE_TTS_DAILY_CAP` | 300 | New voices per UTC day, everyone together |
| `HOPESVOICE_INSTALL_IMAGE_DAILY_CAP` / `HOPESVOICE_INSTALL_TTS_DAILY_CAP` | 12 / 60 | Per install |
| `HOPESVOICE_IP_IMAGE_DAILY_CAP` / `HOPESVOICE_IP_TTS_DAILY_CAP` | 25 / 120 | Per network (hashed IP) |
| `HOPESVOICE_INSTALL_WRITES_PER_MINUTE` / `HOPESVOICE_IP_WRITES_PER_MINUTE` | 30 / 60 | Burst limit on writes |
| `HOPESVOICE_ENABLE_DOCS` | off | `1` turns on `/docs` (local only) |

Only cache misses (real xAI calls) count toward the daily caps. Requests with the admin bearer token skip the per-install and per-network caps.

## Tests

```bash
cd backend
source .venv/bin/activate
pip install -r requirements.txt pytest
pytest
```

Tests use a temporary `BESTWISHES_DATA_DIR` and mock xAI image/TTS calls. They must pass without a real `XAI_API_KEY`.

## Remote board sync

Authenticated, versioned boards per profile, with a small CLI (`scripts/hv_sync.py`). Set `HOPESVOICE_ADMIN_TOKEN` (name only; never commit the value). See [`docs/SYNC.md`](../docs/SYNC.md).

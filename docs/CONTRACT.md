# Hope's Voice caregiver API contract (iOS)

Base URL: `https://hopesvoice.davidgeorgehope.com`

The host may take a few minutes to go live after DNS or infra changes.

Product lock: iPad never calls xAI. All PECS + TTS generation is server-side.

## Install ID (every request)

Each app install makes a random UUID on first launch and sends it on every request:

```
X-Install-ID: 6F1C2B0E-8C44-4E5B-9B53-1D2A5E7C9F10
X-Board-Seed: legacy      # only on installs that existed before per-install boards
```

- **Boards are per install.** `GET /v1/board` returns this install's board. The first time the
  server sees an install ID it starts from a copy of the legacy shared board (when
  `X-Board-Seed: legacy`) or from the 36-word starter board. The board is saved on the first write.
- **Writes need an install ID.** `POST`/`DELETE` routes answer `401` without one.
- **Reads without one** get the frozen legacy board, so older app builds keep showing it.
- **Pictures and voices are a shared, read-only library.** Adding a word that already exists reuses
  its picture and voice with no new generation. `DELETE /v1/cards/{slug}` only takes the button off
  this board. `POST /v1/cards/{slug}/image` gives this board a different picture (first one already
  made by someone else, else a new one) and never replaces the library picture; the response's
  `image_url` points at the chosen picture.
- **Limits.** New generations (cache misses) have daily caps per install, per network, and globally;
  `429` with a human-readable `detail` when one is used up. Clearly abusive words get `422`.

## Paths

| Method | Path | Notes |
|--------|------|-------|
| GET | `/health` | `{ "ok": true }` |
| GET | `/v1/board` | Ordered root items (words + folder stubs) |
| GET | `/v1/board?folder_id={slug}` | Ordered children of a folder |
| GET | `/v1/cards` | Flat word-card list (legacy-compatible) |
| GET | `/v1/cards/{slug}` | One word card (or folder stub) |
| POST | `/v1/cards` | Create/generate word card; optional `folder_id`, `hint`, `image_from` |
| POST | `/v1/cards/{slug}/image` | New picture for a card (audio kept); optional `hint` |
| DELETE | `/v1/cards/{slug}` | Take the word off this board (library assets kept) |
| POST | `/v1/folders` | Create folder stub (no xAI) |
| DELETE | `/v1/folders/{slug}` | Delete folder; **children move to root** |
| GET | `/assets/{slug}/image.png` | Card image |
| GET | `/assets/{slug}/audio.mp3` | Card audio |
| GET | `/system/folder.png` | Static folder icon |
| GET | `/privacy`, `/support` | Public HTML pages |
| GET | `/v1/admin/usage?days=7` | Admin bearer token: daily image/voice cache hits and misses, global and per install |

## JSON shapes

### GET `/v1/board`

```json
{
  "items": [
    {
      "kind": "folder",
      "word": "Food",
      "name": "Food",
      "slug": "food",
      "image_url": "/system/folder.png",
      "folder_id": null,
      "children": ["juice", "ice-cream"],
      "created_at": "2026-09-16T..."
    },
    {
      "kind": "word",
      "word": "I",
      "slug": "i",
      "image_url": "/assets/i/image.png",
      "audio_url": "/assets/i/audio.mp3",
      "folder_id": null,
      "created_at": "..."
    }
  ],
  "folder_id": null,
  "count": 2
}
```

Inside a folder (`?folder_id=food`), `items` are word cards with `folder_id: "food"`.

### GET `/v1/cards` (flat, old clients)

```json
{
  "cards": [
    {
      "kind": "word",
      "word": "juice",
      "slug": "juice",
      "image_url": "/assets/juice/image.png",
      "audio_url": "/assets/juice/audio.mp3",
      "folder_id": "food",
      "created_at": "..."
    }
  ],
  "count": 1
}
```

Optional fields `kind` and `folder_id` may be present; ignore safely if unused.

### POST `/v1/cards`

Request:

```json
{ "word": "apple", "folder_id": "food" }
```

`folder_id` optional (`null` / omit = root). If the slug already exists, assets are **not** regenerated; membership is updated.

`hint` optional: what the word means for the picture, e.g. `{ "word": "can", "hint": "able to" }`, so a word with several senses gets the right one. Up to 80 characters are used. It is saved on the card.

`image_from` optional: the slug of an existing card whose picture a new card reuses, e.g. `{ "word": "biscuit", "image_from": "cookie" }`. The picture is copied and only the voice is made, so no picture is generated. An unknown slug is `404`. Ignored when the word already exists.

`POST /v1/cards/{slug}/image` takes an optional body `{ "hint": "able to" }`. A new hint replaces the saved one; no body reuses the saved hint.

Response includes `kind: "word"` and `folder_id`.

### POST `/v1/folders`

Request:

```json
{ "name": "Food" }
```

Response:

```json
{
  "kind": "folder",
  "word": "Food",
  "name": "Food",
  "slug": "food",
  "image_url": "/system/folder.png",
  "folder_id": null,
  "children": [],
  "created_at": "..."
}
```

### DELETE `/v1/cards/{slug}`

```json
{ "ok": true, "deleted": "bubble" }
```

### DELETE `/v1/folders/{slug}`

Children are moved to root (not deleted):

```json
{
  "ok": true,
  "deleted": "food",
  "moved_to_root": ["juice", "ice-cream"]
}
```

## Remote board sync

Authenticated, versioned per-profile boards live under `/v1/sync/*`. They are documented in [`SYNC.md`](SYNC.md); every route needs a bearer token, unlike the card routes above.

## Persistence

- Word assets: `data/cards/<slug>/{image.png,audio.mp3,meta.json}`
- Board trees: `data/boards/<install-id>.json` (`folders`, `card_folder`, `root_order`, `pictures`); `data/board.json` is the frozen legacy board
- Voice cache: `data/system/tts/<hash>.mp3` (keyed by normalized text + voice); daily usage: `data/system/usage/<date>.json` (IPs hashed)
- Folder icon: `data/system/folder.png` → `/system/folder.png`
- Sync versions, device-token hashes and pictures: `data/sync/` (never public, never in git)

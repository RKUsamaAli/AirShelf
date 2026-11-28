# Gallerybeam HTTP API (v1)

This is the contract between the server running on the iPhone and the web
gallery served to browsers. The Swift implementation lives in
`ios/GallerybeamKit/Sources/GallerybeamCore/GallerybeamService.swift`; the browser
client in `web/src/api.ts`. Both must follow this file.

Base URL: `http://gb.local` or `http://<device-ip>` (port 80; `8080` if 80 is unavailable). Everything is
read-only. There are no upload, delete or rename endpoints in v1.

## Connections

The phone can share through several **connections** at once, for example one
per friend. Each connection has its own link token and PIN, and either shares
the whole library or a fixed set of items. Everything below is answered as
the connection the request signed in to:

- A connection that shares a selection sees only those items. Any other id
  returns `404`, `/api/folders` is empty, and album endpoints return `404`.
- A turned-off connection's link returns `403 {"error":"share_off"}`, and its
  PIN no longer signs in. Turning it off ends its open sessions at once.

## Authentication

Every endpoint except `GET /`, `GET /assets/*`, `GET /api/ping` and
`POST /api/auth` needs one of:

| Method | How |
|---|---|
| Token | `?t=<token>` in the query, or header `X-Gallerybeam-Token: <token>` |
| Session cookie | `gallerybeam_session`, set by `POST /api/auth` |

- The token is 128 random bits (32 hex chars), new each time sharing starts.
  It is embedded in the link and QR code shown in the app.
- The PIN is 4 digits, new each time sharing starts.
- 5 failed attempts (wrong PIN or wrong token) lock `POST /api/auth` for 60
  seconds for everyone.
- Sessions live until sharing stops. Stopping sharing invalidates every token,
  PIN and session.
- A device the phone owner kicked is refused (`403 {"error":"blocked"}`) until
  sharing restarts.

The web client exchanges the link token for a cookie on first load, then
removes `t` from the address bar, so `<img>` and `<video>` URLs work without a
token.

### `POST /api/auth`

Body (JSON), one of:

```json
{ "pin": "1234" }
{ "token": "9f86d081884c7d659a2feaa0c55ad015" }
```

| Result | Status | Body |
|---|---|---|
| OK | `200` | `{"ok":true}` plus `Set-Cookie: gallerybeam_session=…; Path=/; HttpOnly; SameSite=Lax` |
| Wrong | `401` | `{"error":"bad_credentials","attemptsLeft":3}` |
| Locked | `429` | `{"error":"locked","retryAfter":42}` plus `Retry-After: 42` |
| Kicked device | `403` | `{"error":"blocked"}` |

## Errors

Errors are JSON: `{"error":"<code>"}` with a matching status.

| Status | `error` |
|---|---|
| 400 | `bad_request` |
| 401 | `unauthorized`, `bad_credentials` |
| 403 | `blocked` |
| 404 | `not_found` |
| 409 | `not_ready` (video still converting; also has `progress`) |
| 416 | range not satisfiable (no body, `Content-Range: bytes */<size>`) |
| 429 | `locked` |
| 500 | `server_error` |
| 503 | `unavailable` (e.g. iCloud download failed, photo access revoked) |

## Ids and versions

- `id` is opaque and URL-safe (`[A-Za-z0-9_-]`). On iOS it is the PhotoKit
  `localIdentifier`, base64url-encoded.
- `version` is the asset's last modified time in epoch milliseconds, as a
  string. Media URLs carry `?v=<version>`, so an edited photo gets a new URL
  and old browser cache entries are never reused.

## Paging

List endpoints take `cursor` and `limit` (default 100, max 500). `cursor` is
the item offset as a decimal string (`""` or missing = start). Responses carry
`nextCursor` (`null` at the end) and `total`, so the client can size its
scroll area up front and jump straight to any page.

## Endpoints

### `GET /`
The web client (`index.html`). `/assets/*` are its hashed static files.
No auth.

### `GET /api/ping`
`{"ok":true}`. No auth. The client polls this to detect a lost connection.

### `GET /api/info`
```json
{
  "name": "Usama's iPhone",
  "platform": "ios",
  "appVersion": "1.0",
  "images": 10432,
  "videos": 512,
  "idleTimeoutMinutes": 30,
  "shareName": "Ali",
  "scope": "selection"
}
```
`shareName` is the connection's name; `scope` is `all` or `selection`.

### `GET /api/media?type=image|video&cursor=&limit=100`
The whole library, newest first. Leaving out `type` returns both.
```json
{
  "items": [
    {
      "id": "QUJDLTEyMy9MMC8wMDE",
      "type": "image",
      "width": 4032,
      "height": 3024,
      "duration": null,
      "size": null,
      "createdAt": 1732780800000,
      "mime": "image/heic",
      "version": "1732780812000",
      "name": "IMG_0001.HEIC"
    }
  ],
  "nextCursor": "100",
  "total": 10432
}
```
- `duration` is in seconds (videos only).
- `size` is in bytes when known cheaply (it can be `null` on iOS).
- `createdAt` is in epoch milliseconds.
- `mime` is the original file type.

### `GET /api/folders?parent=`
The folders and albums at one level. An empty `parent` means the root.
```json
{
  "folders": [
    { "id": "…", "name": "Recents", "kind": "album", "count": 10944, "coverId": "…", "coverVersion": "…" },
    { "id": "…", "name": "Trips", "kind": "folder", "count": 3, "coverId": null, "coverVersion": null }
  ],
  "path": [ { "id": "…", "name": "Trips" } ]
}
```
- `kind: "folder"` holds more folders and albums: open it with `/api/folders?parent=<id>`.
- `kind: "album"` holds media: open it with `/api/folders/<id>/media`.
- `count` is the number of children for a folder, or of media for an album.
- `path` is the list of ancestors from the root down to and including
  `parent`, used for breadcrumbs. It is empty at the root.

### `GET /api/folders/{id}/media?type=&cursor=&limit=100`
Same shape as `/api/media`, but only for that album. The response also has
`"folder": {"id": "…", "name": "…"}` and `"path"` as above.

### `GET /thumb/{id}?v={version}&size=300`
A JPEG thumbnail whose longer side is `size` px. `size` is clamped to the
range 64–1024 and rounded to one of 160, 300, 600 or 1024.

### `GET /image/{id}?v={version}`
The full image. HEIC is converted to JPEG unless the request's `Accept`
header contains `image/heic` (Safari can show HEIC; Chrome, Firefox and
Windows can't). Other formats (JPEG, PNG, GIF) are sent as they are.

### `POST /api/video/{id}/prepare?compat=0|1`
Call this before playing. With `compat=1` (the browser can't play HEVC), an
HEVC video is converted to H.264 in the background.
```json
{ "ready": true,  "progress": 1.0, "converted": false }
{ "ready": false, "progress": 0.37, "converted": true }
```
Poll it every second or so until `ready` is true. Videos stored only in iCloud
are downloaded to the phone first, which also shows as `ready: false`.

### `GET /video/{id}?v={version}&compat=0|1`
The video stream.
- `compat=1` serves the H.264 copy made by `prepare`, and returns
  `409 not_ready` until that copy exists.
- `Range: bytes=start-end` returns `206 Partial Content` with `Content-Range`.
  Every response has `Accept-Ranges: bytes` and an exact `Content-Length`.
- A missing or multi-range `Range` header gets the whole file (`200`). Only
  the first range is honoured.

### `GET /download/{id}`
The original file with
`Content-Disposition: attachment; filename="…"; filename*=UTF-8''…`.
Supports `Range`, so downloads can resume.

## Caching

| Resource | Headers |
|---|---|
| `/thumb`, `/image`, `/video` with `?v=` | `Cache-Control: public, max-age=31536000, immutable` |
| the same without `?v=` | `Cache-Control: no-cache` |
| `/thumb`, `/image` | `ETag` too; `If-None-Match` gets `304` |
| `/api/*` | `Cache-Control: no-store` |
| `/` (index.html) | `Cache-Control: no-cache` |
| `/assets/*` (hashed names) | `Cache-Control: public, max-age=31536000, immutable` |

## Streaming rules (server)

- Never load a whole video into memory. Files are sent in 1 MB chunks.
- Images and thumbnails are read into one buffer (a few MB), sent, then
  released.
- The only temporary copies are iCloud-only originals and H.264 conversions.
  They live in a cache capped at 500 MB, with the least recently used files
  removed first, and the cache is cleared when sharing stops.

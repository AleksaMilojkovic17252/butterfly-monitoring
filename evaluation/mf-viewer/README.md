# Moving features viewer (T094)

A small React + Leaflet client in TypeScript of the project's Moving Features API (`/api/v1/mf/`, D-136, D-138), to show that
the tracks can be read and animated outside the app and QGIS. It is an evaluation tool, not part of the product:
it runs only on the developer's laptop with Vite's dev server.

## Run

The stack must be up. `OGC_AUTH` is an admin credential, as for `scripts/ogc-smoke.sh`
(docs/setup/ogc-access.md). Put it in a `.env` file in this folder (git-ignored). In fish, from the repo root:

```fish
cd evaluation/mf-viewer
npm install
cp -n .env.example .env   # once; then write your token into .env
npm run dev
```

A variable set in the shell wins over the file.

`npm run typecheck` checks the types; `npm run dev` does not.

Open the address Vite prints (`http://localhost:5173`). `MF_BASE` changes the server (default
`http://localhost:8080`). The dev server forwards `/api/v1/mf/` there and adds the `Authorization` header, so the
token never reaches the browser and the API needs no CORS. It listens on `localhost` only: whoever reaches it
reads the API as an admin.

## What it reads

| Request | Used for |
|---|---|
| `collections/{focal-follows \| observer-routes}/items?limit=100` and its `next` links | The list and each feature's properties |
| `…/items/{id}/tgsequence?limit=100` and its `next` links | The track: each `MovingPoint` is drawn on its own, so a GPS gap is a break |
| `…/items/{id}/tproperties/speed` | The colour of each segment (the speed is `Step`) |

The time slider interpolates linearly between the instants of a `MovingPoint`. In a gap the marker is hidden.
The play button runs the track at 10× real time (`PLAYBACK_SPEED` in `src/TrackSlider.tsx`), gaps included.

The background tiles come from OpenStreetMap, so the viewer's computer asks that server for the area it shows.

## STINUUM (VERIFY)

STINUUM ([aistairc/mf-cesium](https://github.com/aistairc/mf-cesium), MIT) is a CesiumJS library with a Node web
app, "Stinuum Web". Read on 2026-12-07 from its README, wiki and the source on `master` (last commit seen:
2025-09-16). **It was not installed or run.**

- It takes MF-JSON by drag and drop, upload or pasted text, or from an MF-API server.
- The server address is not typed in the UI: it is `pygeoapi_server_url` in `Stinuum Web/system.json`
  (`ConnectFunction.js`, `app.js`).
- **No way to send an `Authorization` header** was found: its requests set only `Content-Type` and `Accept`.

So it cannot read this API, which is for admins, without changing its code. It was not looked at further, and the
FOSS4G 2026 workshop material the ticket mentions was not found.

## Results

The developer's run against the dev stack with an admin token, on the laptop. As reported by the developer; the
number of features and tracks tried was not noted.

| Date | Collection | What worked | What did not |
|---|---|---|---|
| 2026-12-07 | `focal-follows` | Features listed, tracks opened, time slider and play | Nothing reported |
| 2026-12-07 | `observer-routes` | Features listed, tracks opened, time slider and play | Nothing reported |

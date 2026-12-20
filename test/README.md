# End-to-end test tooling

Offline UI tests: a mock Immich server the app talks to over real HTTP, the
XCUITest classes that drive the app against it with the remote, plus checks
that keep the mock honest against the Immich API.

## Layout

- `mock-immich/server.py` — FastAPI mock of the endpoints the app uses
  (`/server/version`, `/albums`, `/albums/{id}`, `/search/metadata`,
  `/assets/{id}`, `/assets/{id}/thumbnail`, `/auth/login`). Serves real
  PIL-generated JPEGs so a slideshow actually renders. Its albums can be
  changed at runtime (see "Changing the mock's albums" below).
- `openapi/immich-openapi-specs.json` — vendored Immich OpenAPI spec.
- `openapi/check.py` — validates the mock's responses against the vendored
  spec (fails on divergence) and reports drift vs the latest upstream spec.
- `pyproject.toml` / `uv.lock` — Python deps, pinned with [uv](https://docs.astral.sh/uv/).

## Running it

From the repo root:

```sh
just e2e             # start mock -> run every UI test that needs it
just e2e-snapshots   # start mock -> run the journey -> export screenshots
just openapi-check   # validate the mock against the spec + report drift
just openapi-drift   # drift only (fast, no server)
```

Screenshots land in `test/snapshots/` (gitignored): first boot, settings
before/after configuring, albums, album details, album assets, slideshow and
paused slideshow.

The app is pointed at the mock via launch arguments the UI test passes
(`-uiTestImmichURL`, `-uiTestImmichAPIKey`, `-uiTestReset`, and
`-uiTestResetCaches` to start with empty on-disk caches); these only take
effect when set, so normal launches are unaffected.

## The UI tests

They live in `app/BigImmichUITests/` and use the tvOS remote (focus + Select /
Menu), never taps:

- `BrowsingUITests` — albums grid, album details, asset grid, focus moves and
  focus restore on the way back; and each of those views across two launches
  with the server changed in between (cached view first, then the refresh).
- `SettingsUITests` — first boot, the Settings screen of an unconfigured and
  of a configured app, the sidebar, the two-stage Menu button.
- `SlideshowJourneyUITests` — the screenshot journey, typing the credentials.
- `Support/AppLauncher.swift` — launching the app against the mock, the mock's
  control endpoints, remote/focus helpers, reading a grid's cells.

A grid cell tells the tests which asset's image it shows through its
accessibility identifier (`thumbnail:<asset id>`), so "the right cover under
the right title" is asserted without comparing pixels.

`just e2e` runs them on one simulator, one at a time (`-parallel-testing-enabled
NO`): they share the mock's state. The mock's address reaches the tests as
`MOCK_IMMICH_URL`; set `MOCK_IMMICH_PORT` for `just e2e` to use another port.

## Changing the mock's albums

The mock starts with two albums (Vacation, Family). UI tests change that
through control endpoints under `/__test__/`, which are not part of Immich and
are not checked against the spec. They exist so a test can make the server
differ between two launches of the app: launch, quit, change the server,
launch again with the app's caches still on disk.

| Request | Effect |
| --- | --- |
| `POST /__test__/reset` | restore the default albums, release a hold |
| `POST /__test__/albums` | add an album; body fields (all optional): `albumName`, `id`, `assets`, `thumbnail`, `startDate`. By default it gets two assets of its own, so its thumbnail differs from every other album's, and a start date that puts it first in the app's grid |
| `PATCH /__test__/albums/{id}` | change `albumName`, `thumbnail` (cover), `assets` or `startDate` |
| `DELETE /__test__/albums/{id}` | remove the album |
| `POST /__test__/hold` | make every `/api/` request wait, so a test can look at what the app shows from its cache before the refresh lands |
| `POST /__test__/release` | let the waiting requests through |

The state lives in the server process, so tests that use these endpoints must
not run in parallel against the same server, and each one resets it first.

## When the spec drifts

If `openapi-drift` reports differences, Immich changed the API. Re-vendor the
spec (download `open-api/immich-openapi-specs.json` from the Immich repo into
`openapi/`), then review the models in `app/ImmichAPI` and the mock for any
part the app depends on.

## CI

Everything that needs the mock lives in a **separate** workflow, `e2e.yml`,
with two jobs:

- `ui-tests` runs `just e2e` (browsing, settings and the slideshow journey) on
  every PR, on pushes to `main` and on manual dispatch.
- `e2e` runs the OpenAPI conformance + drift check and the screenshot journey,
  uploading the screenshots as an artifact, on pushes to `main` and on manual
  dispatch only.

The fast `ci.yml` (every PR) does not touch Immich: it formats, lints, builds
(Debug and Release), runs the unit tests and checks the coverage floor.

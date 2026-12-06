# Releasing

How v1.0.0 was cut on 2026-12-06, step by step. Follow the same path for later versions.

| Where | What |
|---|---|
| GitHub | https://github.com/ldallacqua/stellar-blade-collectiblepins/releases (public repo) |
| Nexus Mods | https://www.nexusmods.com/stellarblade/mods/4280 (v3 mod id `33517924782264`) |
| Nexus main file | "CollectiblePins", v3 file id `33517924797009` (game-scoped `19025`) |

## 1. Prepare

1. Set `VERSION` in `CollectiblePins/scripts/main.lua`.
2. Add a `## X.Y.Z - YYYY-MM-DD` section to `CHANGELOG.md`. The release notes are built from it.
3. Run `node tools/package.js` (Node 22.2 or later). It checks the CHANGELOG section and writes
   `dist/CollectiblePins-X.Y.Z.zip`, `SHA256SUMS.txt` and `RELEASE_NOTES.md`.
4. Open a PR to `main`. CI (`.github/workflows/ci.yml`) checks the Lua syntax with Lua 5.4 and
   builds the package.

## 2. Merge without leaking an email address

The history was rewritten on 2026-12-06 so that every commit uses
`186446537.ldallacqua@users.noreply.github.com`.
- `gh pr merge --author-email <that address>` failed with "Invalid email address".
- Merge locally instead: on `main`, `git merge --no-ff <branch>`, then push. GitHub marks the PR
  as merged once the commits reach `main`.
- Check `git config user.email` first.

## 3. Tag: GitHub builds, attests and publishes

```powershell
git tag -a vX.Y.Z -m "CollectiblePins X.Y.Z"
git push origin vX.Y.Z
```

`.github/workflows/release.yml`:
- checks that the tag equals `VERSION`;
- builds the zip;
- attests its build provenance (only while the repo is public);
- creates the release with the zip, `SHA256SUMS.txt` and the notes.

## 4. Verify

```powershell
gh release download vX.Y.Z -D <empty folder>
Get-FileHash <folder>\CollectiblePins-X.Y.Z.zip -Algorithm SHA256   # equals SHA256SUMS.txt
gh attestation verify <folder>\CollectiblePins-X.Y.Z.zip --repo ldallacqua/stellar-blade-collectiblepins
```

The archive is reproducible. Entries are sorted, timestamps come from the tagged commit, and the
deflate level is fixed. `node tools/package.js` on the tagged commit must give the same SHA-256.

For 1.0.0 (tag on merge commit `1bbecd5`):
- SHA-256 `45f63fd7f68aa3beb6d5ab7bd8f319d231864709caec457086734e83d9765c30`;
- MD5 `3baa31684f22b43cbd1cad6293df4ca4`;
- 98009 bytes.

The local build matched. The attestation names `release.yml@refs/tags/v1.0.0`.

## 5. Nexus Mods: upload the same zip through the API

Upload the zip **downloaded from the GitHub release**, so both sites serve the same bytes.

- **API key**: Windows Credential Manager, target `Sovngarde_NexusApiKey` (the user's Sovngarde
  project), fallback `ModOrganizer2_APIKEY`. `tools/nexus-api.ps1` reads it in-process.
- The helper only calls `https://api.nexusmods.com/` and removes the key from its output. Never
  print the key or send it anywhere else.
- **Spec**: https://api-docs.nexusmods.com (OpenAPI 3, `v3`).
- No endpoint creates a mod page. The page was created on the website.

```powershell
powershell -ExecutionPolicy Bypass -File tools\nexus-api.ps1 -Method POST -Url https://api.nexusmods.com/v3/uploads -Body '{"size_bytes":98009,"filename":"CollectiblePins-1.0.0.zip","md5":"<hex md5>"}'
```

1. `POST /v3/uploads` with `{size_bytes, filename, md5}`. `md5` (hex) is required since
   2026-12-01. The call returns `id` and `presigned_url`.
2. `PUT` the bytes to `presigned_url`. The URL signs these headers, and all three must match:
   - `Content-Disposition: attachment; filename="<filename>"`;
   - `Content-MD5: <base64 of the binary md5>`, for example
     `openssl dgst -md5 -binary <zip> | base64`;
   - `Content-Type: application/octet-stream`. With `application/zip` the storage answered
     `SignatureDoesNotMatch`.
3. `POST /v3/uploads/{id}/finalise`, then poll `GET /v3/uploads/{id}` until
   `state` is `available`. That took under 5 s.
4. Attach the upload:
   - **First file** (done for 1.0.0): `POST /v3/mod-files` with:
     - `upload_id`, `mod_id: "33517924782264"`, `name: "CollectiblePins"`;
     - `version`, `file_category: "main"`;
     - `description` (≤255 characters, with the SHA-256 and the release link);
     - `primary_mod_manager_download`, `show_requirements_pop_up` and `update_mod_version`, all
       `true`.
   - **Later versions**: `POST /v3/mod-files/33517924797009/versions` with the same fields minus
     `mod_id`, plus `archive_existing_file: true`, so the old version moves to Old files.
5. Update the page text: `PATCH /v3/mods/33517924782264` with `{"description": "<BBCode>"}`.
   - The text lives in `release/nexus-description.bbcode`. Update its version, SHA-256 and links
     first.
   - `summary` (≤350 characters) is the short description.

Set on the website, not through the API:
- **Media**: thumbnail and gallery. The images are the assets of the GitHub `media` release.
  - The gallery card's "…" menu has "Set as thumbnail" and "Edit title".
  - Dragging to reorder did not work with the browser automation.
  - Keep the "Media: AI-Generated" flag on the General step in line with the images. Since
    the real-capture thumbnail, it is off; "Mod content: AI-Generated" stays on for the code.
- The header banner: Chrome's canvas fingerprinting protection blocks the site's crop dialog, so
  it was not set for 1.0.0.

## Thumbnail and screenshots

The user rejected the first, AI-generated thumbnail because it showed a world map and pin icons
that do not exist in the game. The rule since then: **every image is built from real captures.**

- An image model (Codex `image_gen`, given real screenshots and told not to change them) still
  redrew details on all 6 tries. Eve's outfit patch "UNITED GENOM" became "CAUTION"; compass
  icons, map contours and pins changed. Do not use it for anything that shows the game or the mod.
- What worked: 4K captures (`tools/debug/capwin.ps1 -Full`), composited in HTML/CSS and rendered
  with headless Edge.
  - Real pixels throughout: Eve, the compass bar cut from the same capture, the map in a panel.
  - Added only the title, a frame and light adjustments.
  - Render command: `msedge --headless=new --window-size=1920,1080 --screenshot=<png> file:///<html>`.
- Lighting: Eve in the canyon's shade reads badly at thumbnail size. Walk her into the sun with the
  light behind the camera.
- Camera control: desktop control's `mouse_move` turns the game camera. Relative `SendInput`
  moves from a script did not. Pressing S makes Eve walk toward the camera and face it.
- Pick a compass crop whose background is uniform (sky). The bar is translucent, so rock shows
  through it on a dark layout.
- The 1.0.0 thumbnail is option 5: sunlit Eve on the left, the zoomed English map in a tilted
  panel, the compass on top. It is `thumbnail.jpg` in the `media` release.
- **Requirements**: file-to-file, "UE4SS 3.1.0 for StellarBlade" (mod 148).
- **Publish**: the user approves before it is clicked.
- The Nexus login's Cloudflare check failed in the desktop app's built-in browser. Claude in Chrome
  (the user's own Chrome) worked.

Possible automation: Nexus offers a GitHub Action for uploads. It needs the API key as a repository
secret, which only the user should set up.

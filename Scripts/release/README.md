# Scripts/release — headless Mac App Store submission toolkit

Build, check, upload and submit the store version without opening Xcode or a browser.

Credentials: an ASC API key at `~/.appstoreconnect/` (api_key.json +
private_keys/AuthKey_<KEY_ID>.p8) — the key/issuer IDs are read from there and,
for `build_appstore.sh`, from `ASC_API_KEY_ID` / `ASC_API_ISSUER_ID` env vars; they are
deliberately not committed. Needs `pip install pyjwt`.

| File | What it does |
|---|---|
| `asc.py` | Minimal ASC REST client. `python3 asc.py METHOD /v1/path ['{json}']`. Also importable (`asc.call(...)`). |
| `build_appstore.sh` | xcodegen → archive (APPSTORE build) → verify (sandboxed, starts no programs, no code of the direct download, version matches VERSION) → signed .pkg in `.build/appstore/export`. Sends nothing. **`UPLOAD=1` also uploads it** and needs `ASC_API_KEY_ID` and `ASC_API_ISSUER_ID`. |
| `ExportOptions.plist` | app-store-connect export options (team 9X8FDSW5D8, automatic signing). |
| `submit.py` | Attach a build to the version + create/submit the review submission. Gated: `CONFIRM=1 python3 submit.py <build_id>` actually submits. Finds the App Store version from the VERSION file. |
| `upload_shot.py` | Reserve → chunk-upload → commit one APP_DESKTOP screenshot (2880×1800 PNG) to the version named in VERSION, en-US. Gated: `CONFIRM=1`. |
| `caption.swift` | Composes a raw window capture into a 2880×1800 store frame (violet/plum identity since 2026-07-09). `swiftc -O -o caption caption.swift && ./caption in.png cropX cropY cropW cropH out.png "Headline" "Subhead"`. |

⚠️ Store screenshots must show the **local-only** variant only (sample-data mode:
`USAGEMETER_DEMO=1 USAGEMETER_SCREENSHOT=1` on the APPSTORE build) — imagery of features it lacks
re-triggers the 2.3.1 metadata-mismatch rejection risk.

The current set is in `docs/screenshots/appstore/`, in listing order. `make screenshots` redraws it
(from the APPSTORE build) together with the README and website pictures.

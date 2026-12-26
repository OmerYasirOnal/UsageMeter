# Development, releases and their setup

## Two apps on one Mac

| | Development | Production |
|---|---|---|
| Command | `make dev` | tag `vX.Y.Z` (or `make release-app`) |
| App | `UsageMeter Dev.app` | `UsageMeter.app` |
| Bundle ID | `com.omeryasir.usagemeter.dev` | `com.omeryasir.usagemeter` |
| Signing | ad-hoc, this Mac only | Developer ID, notarized |

The dev app has its own settings, notification permission and login item. It **shares**
`~/Library/Application Support/UsageMeter` (the scan cache) with the release, and the
status line entry in `~/.claude/settings.json`. If a change raises
`CacheData.currentVersion`, the two apps rescan after each other: quit one of them. If
the installed release is still 1.3, the first run of a 1.4 build removes 1.3's cache and
saved claude.ai endpoint files there. The two look the same in the menu bar.

Every pull request to `main` runs the tests and builds all variants (`ci.yml`). It can
also be started by hand on any branch (Actions › CI › Run workflow).

## Releasing

1. Set the version in `VERSION`, `project.yml` and on both website pages (`docs/index.html`,
   `docs/tr/index.html`; `Scripts/check_version.sh` compares them), rewrite the pages' "New in
   version" part and `docs/llms.txt`, and add a section to `CHANGELOG.md`.
2. Open a pull request to `main`; merge when CI is green. **Merging publishes the site**,
   which describes the new version: publish the release right after.
3. Build the release, one of:
   - **In GitHub Actions** (needs the secrets below):
     `git fetch origin && git tag vX.Y.Z origin/main && git push origin vX.Y.Z`
   - **On this Mac**, with the merged `main` checked out: `make release-app`, then
     `gh release create vX.Y.Z UsageMeter-macOS.zip --draft --target main --title "UsageMeter X.Y.Z" --notes "$(./Scripts/release/notes.sh)"`
4. Both make a **draft**. Download its zip, open the app once, then press Publish. From
   that moment the in-app update check offers it.
5. Homebrew: `./Scripts/release/make_cask.sh <the published zip>` prints the new
   `Casks/usagemeter.rb` for `OmerYasirOnal/homebrew-tap`. (The Actions run shows it in its
   summary.)
6. App Store, on this Mac. The upload needs the IDs of the App Store Connect API key:

   ```bash
   ASC_API_KEY_ID=... ASC_API_ISSUER_ID=... UPLOAD=1 ./Scripts/release/build_appstore.sh
   ```

   Then the checklist in [`APP_STORE_REVIEW_NOTES.md`](APP_STORE_REVIEW_NOTES.md).

## One-time setup for releases in GitHub Actions

Not needed for releases built on this Mac. Only the account holder should do this.

1. The `production` environment **does not exist yet**. Create it (repository › Settings ›
   Environments › New environment) and add yourself as **required reviewer**, so no run can
   use the secrets without your approval. Without this step GitHub creates it unprotected on
   the first tag.
2. In Keychain Access, export the "Developer ID Application" certificate **with its private
   key** as a `.p12` with a password.
3. Create an App Store Connect API key for notarizing (role Developer is enough).
4. Add the five secrets to the `production` environment. Run these yourself; the name after
   `gh secret set` is what the workflow reads:

   ```bash
   base64 -i DeveloperID.p12 | gh secret set DEVELOPER_ID_P12_BASE64 --env production
   gh secret set DEVELOPER_ID_P12_PASSWORD --env production
   gh secret set ASC_API_KEY_ID --env production
   gh secret set ASC_API_ISSUER_ID --env production
   base64 -i AuthKey_XXXXXXXXXX.p8 | gh secret set ASC_API_KEY_P8_BASE64 --env production
   ```

5. Delete the exported `.p12`. Never commit a certificate or key.

Without the secrets, a tag only runs the tests and warns that no release was created.

## Branches and environments

- `develop`: day-to-day work. A push builds **UsageMeter Dev** (`dev.yml`, environment
  `development`); download the zip from the run's artifacts. It is ad-hoc signed, so the
  first launch needs right-click › Open.
- `main`: what is published. Changes arrive by merging `develop`; the website is served from
  `main /docs`, so **a merge publishes the site**.
- A `vX.Y.Z` tag on `main` makes a draft release (`release.yml`, environment `production`).

## GitHub settings, once (only when publishing is approved)

These change the public repository. Run them yourself, or ask for them to be run.

```bash
gh repo edit OmerYasirOnal/UsageMeter \
  --description "Mac menu-bar app: Claude Code, Codex and AGY limits and token usage by day, project and model. Free, open source, no analytics." \
  --homepage "https://omeryasironal.github.io/UsageMeter/" \
  --add-topic codex --add-topic chatgpt --add-topic menubar-app --add-topic open-source --add-topic token-usage
```

```bash
git push origin main:develop
```

The `development` environment appears by itself on the first push to `develop`. Create
`production` with a required reviewer as described above.


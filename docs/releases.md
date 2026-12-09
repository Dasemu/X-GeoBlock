# Releases

Versions are `X.Y.Z`, starting at `1.0.0`, and are bumped automatically by `.github/workflows/version.yml` (see the Git workflow section in `CLAUDE.md`). The version lives in `package.json` (listed in `.github/version-files`); `scripts/build.mjs` stamps it into the generated manifests, so the root `manifest.json` version is not used for releases.

Every bump on `main` is tagged `vX.Y.Z`, which starts `.github/workflows/release.yml`. It builds both browser packages and publishes a GitHub release containing:

- `x-geoblock-chrome-vX.Y.Z.zip`
- `x-geoblock-firefox-vX.Y.Z.xpi`

The Firefox XPI is unsigned. It can be used for temporary installation and as the input for Mozilla Add-ons signing.

## Version rules

- A merge into `development` (from `feat/*` or `fix/*`) increments the patch component.
- A release PR from `development` into `main` increments the minor component and resets patch to zero: `1.4.7` becomes `1.5.0`.
- A `hotfix/*` merged into `main` increments the patch component.
- The major component is only changed by hand, in a PR that edits `package.json`.

Bump commits start with `chore(release):`, which prevents the version workflow from bumping again. The workflow pushes with the `DEPLOY_KEY` write deploy key, which bypasses the branch protection.

# Build and release

## Validate the candidate

Validate the exact full commit SHA proposed for release. Record the SHA, architecture-specific results, checks not performed and any limitations. A passing CI run does not establish Home Assistant runtime behavior.

- **GitHub Actions:** verify lint, metadata and storage tests, both `amd64` and `aarch64` builds, and container smoke tests on the exact candidate. The smoke test exercises startup and storage checks; AppArmor assertions run on `amd64` only.
- **Local container tests:** record these separately from CI. They do not replace Home Assistant OS runtime testing.
- **Adapted local test Apps:** identify any changed manifest, mounts, slug, profile or version. These results apply to that test copy, not automatically to the candidate image.
- **Home Assistant OS:** validate the candidate on both `amd64` and `aarch64`. If either platform cannot be tested, record it as an outstanding validation gap, not a pass. Record the actual image and platform. Check Ingress, browser reload and WebSocket reconnection, desktop interaction, direct HTTP rejection (`403`), AppArmor profile and denials, settings and history persistence, and a completed download on the intended storage.

On an isolated test instance, verify SMB storage availability and a download on the share. Stop and start the App during a test download, then verify settings, history and download state. With **Require SMB or NFS storage** enabled, verify startup succeeds when the required mount is available and refuses startup without creating a local fallback when it is unavailable. Use disposable storage for outage, removal or other disruptive tests; never simulate a production storage failure. Record SMB and NFS results separately, and do not claim a runtime NFS result when only static or simulated checks were performed. Do not promise interrupted-download resumption unless it was observed.

## Review the Trivy report and upstream image

Review both architecture-specific Trivy job summaries and CycloneDX artifacts for the exact candidate: `amd64` and `aarch64`. Distinguish a successful scan with findings, a successful scan with no reported findings, an unavailable report, and installation or scan failure. Investigate significant findings and record their disposition. Do not treat unavailable results as zero findings or introduce an unapproved severity-based release gate. Embedded Java dependencies and components downloaded at runtime may be absent from either inventory. These CI scans inspect candidate build images; they do not establish the contents of the separately rebuilt published image, complete vulnerability coverage or license compliance.

For upstream image changes, verify the pinned digest and multiarchitecture manifests. Keep `FROM`, `UPSTREAM_IMAGE`, `UPSTREAM_DIGEST`, OCI labels and `/ha-upstream-image` synchronized. After an intentional change to `FROM`, run `--write`, review its diff, then run `--check` and the metadata tests:

```bash
bash scripts/sync-upstream-metadata.sh --write
git diff -- jdownloader/Dockerfile
bash scripts/sync-upstream-metadata.sh --check
bash scripts/test-sync-upstream-metadata.sh
```

Inspect `JDownloader.jar` in both architecture images: compare size and SHA256 with each other and with available official references, and verify an official detached signature when available for that exact binary. When the binary changes, reassess its bundled components and applicable notices. Do not carry forward an old hash or prior scan result as current evidence.

## Prepare and publish a release

1. Check the current `main`, version, tags, GitHub Releases, open PRs, workflows and GHCR tags before editing. Do not reuse or move an existing published version tag.
2. Create `release/X.Y.Z` from the intended base. Update the App version, changelog and relevant documentation. Keep packaged `LICENSE` and `NOTICE.md` copies identical to the repository-root files; lint checks them with `cmp`. Verify upstream notices and component terms at the exact pinned revisions. The MIT license covers the wrapper; it does not automatically cover the complete image, bundled binaries, third-party components or graphical assets. Complete applicable redistribution checks before publication; see [NOTICE.md](NOTICE.md).
3. Open a release PR to `main`. Review the complete diff and require CI for the exact candidate commit. Complete and record the architecture-specific validation above. Keep the PR open until its image has been published and verified.
4. Obtain explicit maintainer authorization for this publication. Set `VERSION` and `CANDIDATE_SHA` explicitly in the Bash environment to the numeric release version and full 40-character SHA of the validated commit. The following subshell refuses to proceed if either is missing or any check fails:

   ```bash
   (
     set -euo pipefail

     : "${VERSION:?Set VERSION explicitly (for example 1.2.3)}"
     : "${CANDIDATE_SHA:?Set CANDIDATE_SHA to the full validated commit SHA}"

     if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
       printf 'ERROR: VERSION must use numeric X.Y.Z format.\n' >&2
       exit 1
     fi
     if [[ ! "$CANDIDATE_SHA" =~ ^[0-9a-f]{40}$ ]]; then
       printf 'ERROR: CANDIDATE_SHA must be a full 40-character lowercase Git SHA.\n' >&2
       exit 1
     fi

     git cat-file -e "${CANDIDATE_SHA}^{commit}"
     candidate_commit=$(git rev-parse --verify "${CANDIDATE_SHA}^{commit}")
     if [[ "$candidate_commit" != "$CANDIDATE_SHA" ]]; then
       printf 'ERROR: CANDIDATE_SHA does not identify that exact commit.\n' >&2
       exit 1
     fi

     candidate_version=$(git show "${CANDIDATE_SHA}:jdownloader/config.yaml" |
       sed -nE 's/^version:[[:space:]]*"?([0-9]+\.[0-9]+\.[0-9]+)"?[[:space:]]*$/\1/p')
     if [[ "$candidate_version" != "$VERSION" ]]; then
       printf 'ERROR: VERSION does not match config.yaml at CANDIDATE_SHA.\n' >&2
       exit 1
     fi

     tag_ref="refs/tags/v${VERSION}"
     if git show-ref --verify --quiet "$tag_ref"; then
       printf 'ERROR: the local version tag already exists.\n' >&2
       exit 1
     else
       status=$?
       if [[ "$status" -ne 1 ]]; then
         printf 'ERROR: could not check local tags.\n' >&2
         exit "$status"
       fi
     fi

     remote_tags=$(git ls-remote --tags origin)
     while IFS=$'\t' read -r remote_sha remote_ref; do
       if [[ "$remote_ref" == "$tag_ref" || "$remote_ref" == "${tag_ref}^{}" ]]; then
         printf 'ERROR: the remote version tag already exists.\n' >&2
         exit 1
       fi
     done <<< "$remote_tags"

     git tag -a "v${VERSION}" "$CANDIDATE_SHA" -m "JDownloader App ${VERSION}"
     if [[ "$(git cat-file -t "$tag_ref")" != tag ]]; then
       printf 'ERROR: the new ref is not an annotated tag.\n' >&2
       exit 1
     fi
     peeled_commit=$(git rev-parse --verify "${tag_ref}^{commit}")
     if [[ "$peeled_commit" != "$CANDIDATE_SHA" ]]; then
       printf 'ERROR: the tag does not point to CANDIDATE_SHA.\n' >&2
       exit 1
     fi

     git push --no-follow-tags origin "$tag_ref"
   )
   ```

   The remote lookup must succeed before tag creation. If the tag appears after that check, a conflicting remote tag must never be overwritten; an identical tag may already be up to date. Verify the actual publication workflow and its target commit before proceeding. If a push fails after local tag creation, stop and inspect local and remote state before retrying. Never force, move or replace a published tag.
5. Follow the tag-triggered publication workflow to completion. The pinned workflow publishes only for a `v*` tag push in this repository and verifies that the tag matches `jdownloader/config.yaml`. It authenticates to GHCR with `GITHUB_TOKEN`; the pinned builder actions use GitHub's OIDC identity for Cosign signing. PR and `main` builds do not publish.
6. Verify both architecture publication jobs and the multiarchitecture manifest job. Inspect the GHCR index and platform manifests, record their digests, and verify anonymous access to `linux/amd64` and `linux/arm64`. Tag-triggered publication rebuilds images, so do not claim their digests are identical to CI-tested artifacts unless that identity was independently established. Anonymous checks require a genuinely unauthenticated or isolated environment; do not modify existing Docker credentials. With the validated `VERSION`, inspect the image and pull both platforms:

   ```bash
   (
     set -euo pipefail
     : "${VERSION:?Set VERSION to the published release version}"
     IMAGE="ghcr.io/r-jean-pierre/home-assistant-jdownloader-app:${VERSION}"
     docker buildx imagetools inspect "$IMAGE"
     docker pull --platform linux/amd64 "$IMAGE"
     docker pull --platform linux/arm64 "$IMAGE"
   )
   ```

7. Only after the published image is available and verified, merge the release PR so Store metadata points to an available image. On Home Assistant, verify installation from the Store and record the image and platform tested. After separate explicit authorization, create the stable GitHub Release from the existing tag, mark the latest stable release appropriately, and verify its URL, tag and status.

## Retention

Keep stable version tags and their corresponding GHCR images available: Home Assistant backup restoration may require a historical image version. Treat disposable CI caches separately; they are not release images and do not replace versioned images.

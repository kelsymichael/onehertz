# Releasing OneHertz

A release is a disk image, `OneHertz.dmg`, that anyone on macOS 27 can download, open and
drag to Applications without a warning. It is Developer ID signed with the hardened
runtime, notarized by Apple, stapled, and published on the public repository's Releases
page. kelsy.design links to it.

`script/release.sh` does all of it on your Mac except the publishing, which it prints for
you to run. Releases are built locally, not in CI, so the signing certificate and notary
credentials never leave your keychain.

## One-time setup

1. **Apple Developer Program.** Developer ID signing and notarization need a paid
   membership.
2. **Developer ID Application certificate.** In Xcode: Settings > Accounts > your team >
   Manage Certificates > + > Developer ID Application. Then find its full name:

   ```sh
   security find-identity -v -p codesigning
   ```

   Put the line's quoted name (it starts `Developer ID Application:`) into
   `.local/release-identity`. `.local/` is git-ignored; the name holds your team ID, so it
   must never be committed.
3. **Notary credentials**, stored in your keychain under the name `onehertz-notary`. An App
   Store Connect API key (Users and Access > Integrations > Team Keys, role Developer) is
   the tidiest:

   ```sh
   xcrun notarytool store-credentials onehertz-notary \
     --key <path to AuthKey_XXXXXXXXXX.p8> --key-id <key id> --issuer <issuer id>
   ```

   An Apple ID with an app-specific password works too (`--apple-id`, `--team-id`,
   `--password`). Use another profile name with `ONEHERTZ_NOTARY_PROFILE`.
4. **Your private words**, for `script/check_public.sh`: put your names, handles, machine
   names, private project names and anything else that should never go public into
   `.local/private-words`, one per line.

## Each release

1. Raise `OneHertz.version` in `Sources/OneHertzCore/OneHertz.swift`, land it through a PR,
   and pull `main`.
2. `script/release.sh`. It refuses uncommitted edits, builds the app with
   `ONEHERTZ_RELEASE=1`, checks that no path from your Mac is inside it, makes and signs the
   disk image, waits for Apple's notarization, staples the ticket, and checks the image and
   the app inside it with Gatekeeper. Everything lands in a new
   `dist/release-<version>-<time>/` folder, with Apple's notary log.
3. Run the `gh release create` command it prints, from your Mac, against the public
   repository. The asset is always named `OneHertz.dmg`, so this URL always serves the
   newest release:

   `https://github.com/<owner>/onehertz/releases/latest/download/OneHertz.dmg`

4. kelsy.design needs no change per release if its download button points at that URL
   (or at a `kelsy.design/onehertz/download` redirect to it).

Release builds use the bundle id `design.kelsy.onehertz` and the name OneHertz. Dev
builds from `script/build_app.sh` are `design.kelsy.onehertz.dev`, "OneHertz Dev", so the
two never share a Screen Recording grant on a Mac that has both. A release's
`CFBundleVersion` is its UTC build time, so it only grows, whichever repository it is
built from.

## The public copy

The private repository keeps its full history. The public one starts from a scrubbed copy
with a single commit, made by:

```sh
script/export_public.sh ../onehertz-public-<date> \
  --author "Your Name <id+login@users.noreply.github.com>"
```

It copies the files committed at `HEAD`, leaves out what `script/public-export.exclude`
lists, writes `<local path>` and `<scratchpad>` placeholders for local paths in
`research/`, runs `script/check_public.sh` (with your `.local/private-words`) over the copy,
and only then commits, dated noon UTC so no time zone goes public. It pushes nothing. If
the check finds something, fix it here, commit, and export into a new folder.

Before the first push, also:

- set the public repository's commit email to your GitHub noreply address
  (`git config user.email ...` in that clone) and turn on GitHub's "Block command line
  pushes that expose my email";
- turn on private vulnerability reporting (Settings > Security) for `SECURITY.md`.

## Public CI

The private repository's CI runs on the self-hosted Mac mini. A self-hosted runner must
never run pull requests from a public fork: the fork's author can change the workflow and
run anything on that Mac. So the export leaves `ci.yml` out, and the public repository
needs one of:

- **GitHub-hosted macOS runners**, free for public repositories, once an image with
  macOS 27 and Xcode 27 is available;
- **the Mac mini, push-only**: run on pushes to `main` and on branches pushed to the
  repository itself, never `pull_request` from forks; set Actions > General > "Require
  approval for all external contributors"; and take outside changes by pushing the
  contributor's branch yourself after reading it;
- **no CI** on the public copy, with tests run before each export.

## Updates (next)

The plan is Sparkle 2 (2.10.x supports macOS 12 and later) with EdDSA-signed updates and
an appcast at a stable URL on kelsy.design. That adds Sparkle.framework to the bundle,
signed inside-out with the hardened runtime and without `--deep`, and its XPC services can
be left out because OneHertz is not sandboxed. Until then, a new version means downloading
the new disk image; recordings in `~/Movies/onehertz` are never touched by an update.

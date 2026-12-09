# Releasing OneHertz

A release is three files on the public repository's Releases page:

- `OneHertz.dmg`, the app: Developer ID signed with the hardened runtime, notarized by
  Apple and stapled, so it opens without a warning;
- `OneHertz.dmg.sha256`;
- `appcast.xml`, the update feed. Every downloaded OneHertz reads the newest release's copy
  at `https://github.com/<owner>/onehertz/releases/latest/download/appcast.xml` and installs
  the update it names, but only after Sparkle has checked the update's EdDSA signature
  against the public key inside the app.

The asset names never change, so
`https://github.com/<owner>/onehertz/releases/latest/download/OneHertz.dmg` is always the
newest download. kelsy.design links there and needs no change per release.

Releases are built on your Mac, never in CI. The Developer ID key, the notary credentials
and the update signing key stay in your keychain, and neither repository holds anything
secret: anyone can build OneHertz from the public source, and only builds signed with your
keys reach people who downloaded yours.

## One-time setup

All of this lives in your keychain or in `.local/`, which git ignores.

1. **Developer ID Application certificate**, from the Apple Developer Program. Find its
   full name with `security find-identity -v -p codesigning` and put the quoted name (it
   starts `Developer ID Application:`) into `.local/release-identity`. It holds your team
   id, so it must never be committed. Keep an exported `.p12` backup somewhere safe.
2. **Notary credentials**, stored under the keychain profile `onehertz-notary`. Make an
   app-specific password at account.apple.com (Sign-In and Security > App-Specific
   Passwords), then run this and paste the password when it asks, so it never lands in
   your shell history:

   ```sh
   xcrun notarytool store-credentials onehertz-notary --apple-id <Apple ID> --team-id <team id>
   ```

   An App Store Connect API key works too (`--key`, `--key-id`, `--issuer`). Use another
   profile name with `ONEHERTZ_NOTARY_PROFILE`.
3. **The update signing key**, an EdDSA key Sparkle makes once and keeps in your login
   keychain under the account `onehertz`:

   ```sh
   swift package resolve
   .build/artifacts/sparkle/Sparkle/bin/generate_keys --account onehertz
   ```

   `release.sh` reads the public half from the keychain each time, so there is nothing to
   copy. Back up the private half: `generate_keys --account onehertz -x <file>` writes it
   to a file. Write it outside every repository, copy its one line into your password
   manager, then delete the file: anyone with it can sign updates. Without it, updates have
   to be signed with a new key, which Sparkle accepts only while the Developer ID
   certificate stays the same; never replace both at once.
4. **The public repository**, as `<owner>/<name>`, in `.local/public-repo`. The feed URL
   follows from it. To serve the feed from somewhere else, put an https URL in
   `.local/update-feed-url`; it is built into every copy, so choose it once.
5. **Your private words**, for `script/check_public.sh`: names, handles, machine names and
   private project names, one per line, in `.local/private-words`.
6. **uv** (`brew install uv`), which runs the pinned dmgbuild that lays out the disk image
   window.

The first time `codesign`, `generate_keys` or `sign_update` use a key, macOS asks whether
to allow it. Choose Always Allow.

A worktree or the export folder has no `.local/`. There, environment variables take the
place of its files:

| Variable | Stands in for |
|---|---|
| `ONEHERTZ_RELEASE_IDENTITY` | `.local/release-identity` |
| `ONEHERTZ_PUBLIC_REPO` | `.local/public-repo` |
| `ONEHERTZ_PRIVATE_WORDS_FILE` | the path of `.local/private-words` |

The identity can come straight from the keychain:

```sh
ONEHERTZ_RELEASE_IDENTITY="$(security find-identity -v -p codesigning \
  | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1)"
```

## Each release

1. **Version and notes.** Raise `OneHertz.version` in `Sources/OneHertzCore/OneHertz.swift`
   and turn `## Unreleased` in `CHANGELOG.md` into `## <version>, <date>`, with a fresh
   empty `## Unreleased` above it. That section is the release note, shown in the update
   window and on the release page. Land both through a PR and pull `main`.
2. **Publish the source**, so the release's tag points at the code it was built from:

   ```sh
   script/export_public.sh dist/public-<version> \
     --author "Your Name <id+login@users.noreply.github.com>" \
     --onto https://github.com/<owner>/onehertz.git
   ```

   The export lands in this checkout's `dist/`, which git ignores, beside the release
   folders, so a new folder per release does not pile up next to the checkout. Read what
   the new commit changes, then push it from that folder. Push before step 4, so the
   release's tag lands on this commit. If you keep a clone of the public repository for
   reading, such as `../onehertz-public`, bring it up to date afterwards with
   `git -C ../onehertz-public pull --ff-only`; it is never exported into.
3. **Build.** Run `script/release.sh` in the private checkout, with no uncommitted edits.
   It reads its settings from `.local/` there. It can also run in a worktree or in the
   export folder, which holds the same files; there, pass the settings as environment
   variables (see above). Notarization takes a few minutes.
   It builds the app with the feed URL and public key in its Info.plist, checks that no
   path from your Mac is inside it, makes the disk image with its window
   (`script/make_dmg.sh`) and signs it, waits for Apple's
   notarization, staples the ticket, checks the image and the app with Gatekeeper, signs
   the stapled image with the update key, and writes and signs `appcast.xml`. Everything
   lands in a new `dist/release-<version>-<time>/` folder.
4. **Publish.** Run the two `gh` commands it prints: one makes a draft release with the
   three files and your notes, the other makes it the latest once you have read it. Never
   mark a release as a pre-release: `latest` skips those, and so would every update check.
5. **Check.** `releases/latest/download/appcast.xml` names the new version, and the
   downloaded `OneHertz.dmg` matches the `OneHertz.dmg.sha256` in the release folder. In
   the previous release, a check for updates offers the new version. (0.2.0 is the first
   release with updates, so there is no older copy to try it from.)

## The disk image window

Opening `OneHertz.dmg` shows a fixed window: OneHertz on the left, Applications on the
right, and between them a dial's second ticks with the red bead at twelve and a hand-inked
arrow following the dial across, over the icon's tray color and dot grid. The volume shows
the app icon.

- `script/make_dmg.sh <OneHertz.app> <new folder>` makes the image, unsigned, so a design
  change can be checked on any build: open the image it makes. The window's size and the
  icon positions are set at the top of that script and nowhere else.
- `script/dmg_background.swift` draws the background at 1x and 2x for that layout, and
  `script/dmg_settings.py` tells dmgbuild where everything goes. dmgbuild writes the
  window's `.DS_Store` directly, without Finder or AppleScript, so every build looks the
  same, and `make_dmg.sh` checks the result: both icons, the link, the background, the
  volume icon, and no path from your Mac in the layout.
- Finder draws icon labels in black over any background picture and has no dark variant,
  so the window is light in both appearances; only its title bar follows the system.

## How updates work

- Sparkle 2, pinned to one exact version in `Package.swift` and `Package.resolved`. Every
  build embeds `Sparkle.framework`, signed inside out (helpers, framework, app; never
  `--deep`). Only a public build's Info.plist has `SUFeedURL` and `SUPublicEDKey`, so dev
  builds and other people's builds never look for updates; dev builds keep their own
  Check for Updates, which rebuilds the checkout.
- Nothing is fetched until the person agrees. Sparkle asks on the second launch whether to
  check automatically, and "Check for Updates Automatically" behind the window's gear turns
  it off again. A check
  asks GitHub for `appcast.xml` once a day; Sparkle's system profile is off.
- `SUVerifyUpdateBeforeExtraction` checks the disk image's signature before anything in it
  is opened. `SURequireSignedFeed` checks the feed's own signature too: a feed changed by
  anyone without your key cannot add notes, links or a critical flag.
- An update installs when OneHertz quits, or at once with Install and Relaunch. While a
  recording runs, the update waits until it stops, so a recording is never cut short.
  Recordings in `~/Movies/onehertz` are never touched by an update.
- A daily check that finds an update opens Sparkle's window only when you have just opened
  OneHertz or come back to your Mac. Otherwise it takes no focus: the menu-bar mark shows an
  up arrow and the window offers the update.

Release builds use the bundle id `design.kelsy.onehertz` and the name OneHertz. Dev builds
are `design.kelsy.onehertz.dev`, "OneHertz Dev", so the two never share a Screen Recording
grant. A release's `CFBundleVersion` is its UTC build time, so it only grows, which is what
Sparkle compares.

## The public copy

The private repository keeps its full history. The public one grows by one scrubbed commit
per export: `script/export_public.sh` copies the files committed at `HEAD`, leaves out what
`script/public-export.exclude` lists, writes `<local path>` and `<scratchpad>` placeholders
for local paths in `research/`, runs `script/check_public.sh` (with your
`.local/private-words`), and only then commits, dated noon UTC so no time zone goes public.
With `--onto` the commit is the child of the public `main`, so public history is never
rewritten. It pushes nothing. If the check finds something, fix it here, commit, and export
into a new folder.

So the public repository is never edited directly: anything committed only there is gone
after the next export. Outside changes are read there and then made here.

Before the first push of a new public repository, set its commit email to your GitHub
noreply address, turn on GitHub's "Block command line pushes that expose my email", and
turn on private vulnerability reporting (Settings > Security) for `SECURITY.md`.

## Public CI

The private repository's CI runs on the self-hosted Mac mini. A self-hosted runner must
never run pull requests from a public fork: the fork's author can change the workflow and
run anything on that Mac. So the export leaves `ci.yml` out, and the public repository
needs one of:

- **GitHub-hosted macOS runners**, free for public repositories, once an image with
  macOS 27 and Xcode 27 is available;
- **the Mac mini, push-only**: run on pushes to `main` and on branches pushed to the
  repository itself, never `pull_request` from forks; set Actions > General > "Require
  approval for all external contributors";
- **no CI** on the public copy, with tests run before each export.

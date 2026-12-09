# Shortcuts that ran with old state (2026-12-09)

Found while driving the window of a dev build of `main` (586999b) with a screen-control
tool that had the whole screen, so it could send ⌘-shortcuts.

## What was seen

Fresh launch, sidebar and inspector shown:

1. ⌘, opened Preferences; ⌘F then ⌘, closed them; ⌘B hid the sidebar. All as expected.
2. Typed "fig" in the filter field. ⌘B: nothing. ⌘A selected the field's text, so ⌘ keys
   were reaching the app. ⇧⌘B hid the inspector.
3. Showed the sidebar with its toolbar button. ⌘B hid it. ⌘B again: nothing.

So after typing, ⌘B set "sidebar shown" to false whatever it was: the action that ran had
`layout.showsSidebar == true`, the value at launch. In an earlier run, with the sidebar
hidden and text typed, ⌘, showed nothing: its action read the same old `layout`, took the
sidebar for shown and only flipped `showsPreferences`.

Why SwiftUI runs an earlier pass's action after a plain key is typed was not found. The
toolbar's buttons sit in a `ViewThatFits` (three copies of each), but the ⌘, button does
not, so that is not the whole cause.

## The change

No shortcut's action reads a value. Each calls `WorkspaceKeys.press` with its key, on one
object kept for the life of the window, and every pass of `WorkspacePanel.body` sets what
the keys do with that pass's values.

Run under the same steps, the old build failing and the new one passing within about ten
minutes: after typing "fig", ⌘B showed the sidebar and hid it again, and ⌘, with the
sidebar hidden showed it with Preferences open.

## Escape: a fault of the tool, not of the app

The tool's Escape key never reached the app, in any build, so Escape looked broken. It
was not: the maintainer pressed Escape on a keyboard and it cleared the filter. By then
Escape had been moved from a hidden button to `EscapeKey`, which reads the key where key
presses enter the app, and that build is the one the maintainer pressed it in. The hidden
button it replaced was never seen to fail and was never pressed by hand either.

A check of Escape cannot be driven with that tool. Ask the maintainer to press it.

## Not fixed: Exit Full Screen is dimmed

In full screen the View menu's "Exit Full Screen" is dimmed, so its shortcut does nothing;
the green button leaves full screen. Asked directly in a debugger, the window answers
`validateMenuItem:` for that item with YES, so something earlier in the path of the
action refuses it. Not found.

# NoTouchy

Stops people touching or using your unlocked Mac while you're away.

NoTouchy is a small menu bar app for when you leave your Mac running something (a build, a download, an AI agent) and don't want anyone bumping the keyboard or mouse. Activate it and physical input is blocked. The first touch gets a full-screen warning; touch again and an alarm plays.

It is a deterrent, not a security lock. For real protection, lock your Mac.

![Shortcuts settings](docs/settings-shortcuts.png)

## What it does

- **Blocks the keyboard, mouse and trackpad** while active. Moving the pointer is allowed, so a bumped desk doesn't set anything off.
- **Warns first, then alarms.** The first touch shows your message full screen ("NO TOUCHY PLEASE" by default). A second touch plays the alarm: a video you choose, full screen with sound, or a red flash and beep if you haven't chosen one.
- **Lets software keep working.** Only input from a person at the Mac is blocked. Automation tools and screen sharing still get through.
- **Keeps the Mac awake** while active, so long jobs carry on. You can turn this off.
- **Restores your volume** after the alarm.

## Install

Requires macOS 13 or later, on Apple silicon or Intel.

1. Download `NoTouchy-1.0.dmg` from the Releases page.
2. Open it and drag NoTouchy to Applications.
3. Open NoTouchy. It lives in the menu bar and has no Dock icon.
4. Grant Accessibility access when asked (System Settings → Privacy & Security → Accessibility). macOS requires this before any app can block the keyboard and mouse.

## Use

| Action | Default shortcut |
| --- | --- |
| Activate | ⌃⌥⌘L, from any app |
| Deactivate | U (⌃⌥⌘U always works too) |

Both shortcuts can be changed in Settings. You can also set a passcode of at least 4 characters and type it to deactivate; nothing shows on screen as you type.

**Forgot the shortcut and the passcode?** Lock the Mac (pressing Touch ID does it) and sign back in. Locking always deactivates NoTouchy.

One limit to know about: while a password field has the keyboard, macOS hides keystrokes from every other app, so NoTouchy can't block typing into it. ⌃⌥⌘ plus your deactivate key still works there.

![Warning and alarm settings](docs/settings-warning-alarm.png)

## Privacy

NoTouchy makes no network connections and collects nothing. Accessibility access is used only to intercept input while NoTouchy is active. Keys are compared against your deactivate shortcut and passcode, then discarded.

## Build from source

Requires the Swift toolchain (Xcode or the Command Line Tools).

```bash
./build.sh
```

This produces `build/NoTouchy.app`, signed with a Developer ID or Apple Development certificate if your keychain has one, otherwise ad-hoc. With ad-hoc signing, macOS asks for the Accessibility permission again after every build.

To run the logic checks:

```bash
swift run NoTouchyChecks
```

`./release.sh` builds a universal, notarized DMG. It needs a Developer ID certificate and a stored notary profile; see the comments at the top of the script.

## License

MIT. See [LICENSE](LICENSE).

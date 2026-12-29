# Changelog

All notable changes to SaneClick are documented here.

---

## [1.3.9] - 2026-12-19

Built-in actions that rename, reorganize or delete files now ask first. Git
Init and Create .gitignore never replace a file you already have.

- If an action fails, SaneClick tells you what went wrong.
- Making a ZIP, TAR.GZ or minified JSON file, or extracting a TAR.GZ, never
  replaces a file you already have.
- If SaneClick can’t save an action you are editing, your text stays open.
- Importing with Replace duplicates no longer drops a renamed action.
- Start Python Server says when port 8000 is already in use.
- Lowercase Filenames works on every Mac disk.
- Compress to ZIP works on current macOS versions.
- Open in VS Code and Open in Cursor need no setup in Terminal.
- Extract TAR.GZ Here and Open in Xcode appear for the files and projects they
  are made for.
- Get Image Dimensions shows the dimensions.
- Actions on a folder in the Finder sidebar always use that folder, not the
  files selected in the window.
- Secure Delete is now called Delete Immediately. It skips the Trash.
- Importing over an action keeps its "Ask before running" and "When done"
  settings.
- Every screen is tidier: text lines up and windows fit their contents.
- Command-Q now works while a sheet is open, and asks first if you have an
  unsaved action. The welcome stays open until you close it.

---

## [1.3.8] - 2026-12-17

This update no longer sends anonymous usage counts.

---

## [1.3.7] - 2026-12-16

Check your Finder setup and try a dated copy on a practice file. Preview new filenames before you try batch rename. If checkout is interrupted, you can try again.

## [1.3.6] - 2026-11-18

License checks are more reliable. A problem on the license server can no
longer lock an app you paid for.

## [1.3.5] - 2026-09-20

Fixes a launch-time crash that could abort the app while Settings or the
welcome screen was first drawn. Extension status now loads in the
background instead of blocking the interface.

## [1.3.4] - 2026-09-08

Fixes the sidebar count badge so it shows how many actions are on, not
the library total. Turning Enable All off no longer leaves a stale 14
next to 0 active. Also keeps Finder folder guidance on screen after you
add folders, lets you cancel unsaved custom-action edits, keeps same-name
custom actions on their own on/off state, keeps a paid unlock in place
after an update, and lists what shipped since the trial.

## [1.3.3] - 2026-08-18

Restores direct-download license recognition for SaneApps bundle purchases.
Every Finder action works for 14 days; when the trial ends, actions stop
and SaneClick asks to buy once. Also loads the action library before a
Finder click so Duplicate and the rest still run during the trial. Enable
All and per-action switches now have spoken names.

## [1.3.2] - 2026-07-27

Improves fresh-install Finder setup and custom action editing. Also polishes
setup, purchase, and update screens.

## [1.3.1] - 2026-07-04

Important update to onboarding, licensing, and reliability. Recommended for all users.

---

## [1.3.0] - 2026-06-29

Upgraded photo handling. Resize, rotate, convert (including HEIC to JPEG), make
thumbnails, and remove photo info right from your right-click menu. Image actions
now always save the result as a new file rather than editing the original
directly, and run entirely on your Mac.

---

## [1.2.1] - 2026-06-29

Right-click actions now group into folders in the Finder menu, so the new tools
(Copy Text from Image, the PDF actions, and more) are easy to find instead of
buried at the bottom of a long list.

---

## [1.2.0] - 2026-06-28

New right-click actions:

- Copy Text from Image / Save Text from Image — pull the text out of a
  screenshot, photo, or scan, right from the menu. It runs on your Mac, no
  internet.
- Combine Images into PDF, Split PDF into Pages, and PDF to Images — quick PDF
  jobs without opening another app.
- More copy options — copy a file's URL, its name without the extension, its
  parent folder, or a ready-to-paste Markdown link.

New per-action settings:

- When done — choose to copy an action's result, show it in a window, or get it
  in a notification.
- Ask before running — get a confirmation before an action that moves, renames,
  or deletes files. It's on by default for those.

Right-click actions can now group into folders by category.

Your license is now stored in the modern macOS keychain, so the app should stop
asking for keychain permission after updates. Existing licenses move over
automatically. (Direct download builds; the Mac App Store build was already
unaffected.)

---

## [1.1.12] - 2026-06-22

Pro is now free to try for 14 days. Basic remains included after the trial. Direct script execution is now gated by license.

---

## [1.1.11] - 2026-06-22

Pro is now free to try for 14 days. Basic remains included after the trial.

---

## [1.1.10] - 2026-05-19

Fixes license-key paste reliability in activation and settings.

---

## [1.1.9] - 2026-05-11

Repairs fresh direct-download installs where Finder actions could be enabled in SaneClick but absent from Finder because no monitored folders were registered. Direct builds now expose monitored-folder setup, seed standard user folders on startup, preserve user folder choices, and clean up legacy duplicate built-in actions after library updates.

---

## [1.1.8] - 2026-05-11

Fixes category and library Enable All reliability, repairs Finder right-click filtering for file-only and folder-only actions, and restores image conversion actions that use macOS `sips`.

---

## [1.1.7] - 2026-05-11

Shows a single Settings item in the app menu and keeps the settings shortcut behavior consistent.

---

## [1.1.6] - 2026-05-09

Adds Settings, License, About, and bug report access from the Dock and menu bar menus; prevents hiding both app access points at once; improves Finder extension permission scoping; and makes the settings/reporting flow easier to recover from.

---

## [1.1.5] - 2026-04-15

Updates the Pro pricing copy so onboarding, locked actions, and upgrade prompts all show the current $9.99 one-time unlock consistently.

---

## [1.1.4] - 2026-04-03

Fixes Finder extension status refresh so the app updates correctly after returning from System Settings, and repairs the macOS App Store signing lane for the Finder Sync target.

---

## [1.1.3] - 2026-04-01

Adds a Finder footer toggle, restores custom action management in the Mac app, and improves built-in action icon rendering.

---

## [1.1.1] - 2026-03-16

Adds in-app bug reporting with diagnostics from Settings, and improves support and settings consistency.

---

## [1.0.4] - 2026-02-23

Corrective release: align binary metadata with appcast and App Store pipeline.

---

## [1.0.3] - 2026-02-03

### Added
- **Context-aware actions**: Show only relevant items based on selection and file types
- **Import/Export window**: Reliable script import/export flow
- **Background execution**: Running actions no longer steals focus
- **Optional notifications**: Get notified when actions complete
- **Menu bar icon toggle**: Show or hide the menu bar icon
- **Dock visibility toggle**: Control whether SaneClick appears in the Dock
- **Update menu**: Check for updates from within the app

---

## [1.0.2] - 2026-01-29

### Added
- **50+ Actions**: Curated library of Finder context menu actions
- **Script Testing**: Test scripts before saving
- **Security Hardening**: Safe shell patterns for all library scripts

### Changed
- **Rebrand to SaneClick**: Fresh identity, same great functionality

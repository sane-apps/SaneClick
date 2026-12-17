This folder is for SaneClick's Setapp build.

SaneClick ships three ways: direct download (bundle ID `com.saneclick.SaneClick`,
Sparkle updates, 14-day trial then one purchase), the Mac App Store (same bundle
ID, StoreKit) and Setapp. The Setapp build is a separate pair of targets,
`SaneClickSetapp` and `SaneClickExtensionSetapp`, with the `SaneClickSetapp`
scheme and the `Release-Setapp` configuration. It:

- uses bundle IDs `com.saneclick.SaneClick-setapp` and
  `com.saneclick.SaneClick-setapp.FinderSync`. Setapp never lets them change;
- is universal (arm64 and x86_64), Developer ID signed and notarized;
- compiles with the `SETAPP` flag and links the Setapp framework (Swift
  Package, 5.6.0) instead of Sparkle. The direct and App Store targets never
  link it;
- unlocks every action through SaneUI's Setapp licence backend: no trial,
  licence key, purchase, donate link or update checks;
- shares the team-prefixed app group `M78L6FXD48.group.com.saneclick.app` with
  its Finder extension, so it needs no provisioning profile;
- reports a Setapp usage event when someone runs an action from Finder's
  right-click menu, opens the main window or opens SaneClick's menu, and lets
  Setapp show release notes after an update.

Files here:

- `setappPublicKey.pem`: Setapp's public key for the SaneClick app (a public
  key, safe to publish). **It is not in the repository until the SaneClick app
  slot exists in the Setapp portal.** Download it from the version page
  ("Download public key") and save it here. The `SaneClickSetapp` target runs
  `scripts/setapp_public_key_check.sh` before it builds: it refuses a missing
  or malformed key, or a key Setapp issued to one of our other apps, and then
  copies the key into the app's Resources, where the Setapp framework reads it.

Build, sign, notarize and check the archive (maintainer only, on the Mini; needs
the Developer ID key):

```bash
./scripts/SaneMaster.rb setapp_package --project "$(pwd)" --app-name SaneClick --scheme SaneClickSetapp --version 1.3.7
```

Setapp release notes are public customer copy. Keep review-team context in the
private review comments. Never submit for review or release without the
owner's say-so.

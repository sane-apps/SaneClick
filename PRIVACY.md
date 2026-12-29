# Privacy Policy

> [README](README.md) · [ARCHITECTURE](ARCHITECTURE.md) · [DEVELOPMENT](DEVELOPMENT.md) · [PRIVACY](PRIVACY.md) · [SECURITY](SECURITY.md)

**Last updated: December 19, 2026**

SaneClick is built to keep your files, scripts, and automations on your Mac. This page explains what stays local, when the app uses the network, and why.

## Summary

**Your files and script contents stay on your Mac.** SaneClick does not upload them to SaneApps servers.

The direct download and App Store editions send no usage counts or analytics. Earlier versions sent a few anonymous counts, such as trial or licensed launches and update status; current versions send none.

The Setapp edition tells Setapp that the app is being used. Setapp links this to your Setapp account and device, and may also receive technical details such as the app and macOS version. It never receives your files or scripts.

## What SaneClick Does Not Collect

- Your files or script contents on SaneApps servers
- Personal files from your Mac
- Crash reports
- Your passwords
- Usage counts or analytics in the direct download and App Store editions
- Names, email addresses, advertising identifiers, or cross-site tracking identifiers
- Data for sale to advertisers or data brokers

## What Stays Local

SaneClick stores the following locally on your Mac:

- **Scripts and files** in the folders you choose
- **Preferences** in standard macOS defaults
- **App configuration** in local application support files

## When SaneClick Uses The Network

SaneClick itself uses the network only when:

- It checks for app updates, if update checks are enabled
- It validates your license key with SaneApps’ license server (`license.saneapps.com`) when you activate, and rechecks periodically afterward (the app keeps working offline for up to 30 days between checks)

Actions you choose to run can use the network themselves. For example, Run npm install downloads packages from the npm registry.

Your files and script contents are not sent to SaneApps.

## Permissions Used

### File System Access

- **Finder Sync Extension** for Finder integration
- **Application Support** for local configuration

### System Services

- **Finder Extension** for right-click integration inside Finder

## Third-Party Services

SaneClick uses:

- **Sparkle** for update checks
- **Stripe (Stripe Managed Payments)** as Merchant of Record to process direct purchases and tax
- **SaneApps license server (`license.saneapps.com`)** to issue and validate license keys on activation and recheck them periodically
- **Cloudflare Web Analytics** on public website pages for cookie-free aggregate traffic stats, such as page views and referrers

These website services apply to `saneclick.com` pages, not to your files or scripts inside the app.

## Your Control

You can:

- View local settings and scripts
- Turn off update checks
- Uninstall the app and remove its local data

## Contact

Questions about privacy? Email [hi@saneapps.com](mailto:hi@saneapps.com). Do not put private file names, paths, or customer data in a public issue.

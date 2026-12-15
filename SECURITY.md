# Security

## Official downloads

The only official builds of Platine are the files attached to
[github.com/TEK-nologies/platine/releases](https://github.com/TEK-nologies/platine/releases), installed with the
one-line command in the README. Each release ships a `Platine.zip.sha256` file; `install.sh` checks it for you.
Do not trust copies from anywhere else: the code is MIT-licensed, so anyone can publish a modified build.

## Donations

- Platine never handles money. "Give" only opens **https://ko-fi.com/teknologie** in your browser.
- That address is written in the source code (`Platine/Core/Support.swift`), not in an editable settings file, and the
  app only opens an allow-list of sites (`ko-fi.com`, `github.com`). A test fails if this changes.
- If an app asks you for a different donation address, it is not the official Platine.

## What Platine can and cannot do

- No account, no analytics, no tracking. The network requests are listed in the README (Privacy).
- Face Unlock keeps its password in the macOS Keychain; no image is saved or sent (see README, Security).
- The app is signed ad hoc and is **not notarized by Apple** (no paid developer account): macOS will ask you to allow it once.

## Reporting a vulnerability

Please do not open a public issue. Use GitHub's private
[security advisory](https://github.com/TEK-nologies/platine/security/advisories/new) form. You will get an answer as soon as possible.

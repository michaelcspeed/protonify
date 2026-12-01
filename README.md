# Protonify

A native macOS desktop client for [Proton Pass](https://proton.me/pass), built with Flutter.

## How it works

Protonify is a thin UI shell around Proton's own [`pass-cli`](https://proton.me/pass/download). The Flutter app shells out to the official CLI for every operation — listing vaults, reading items, generating TOTP codes, creating and editing entries. Protonify itself never talks to Proton's servers, never sees your master password, and never handles your end-to-end-encrypted vault data directly: all decryption happens inside `pass-cli`, exactly as it does when you run the CLI by hand.

That means:

- **No network access to your vault.** Everything involving your Proton account goes through `pass-cli`, signed and shipped by Proton. The only network request Protonify makes itself is the update check: it asks GitHub for the latest release of this repository and, if you agree, downloads it. No vault data is involved, and the check can be turned off in Settings.
- **Your credentials stay with Proton's CLI.** Login, session, and key material live wherever `pass-cli` stores them — Protonify has no access to them.
- **Auditable surface.** The trust boundary is the official CLI. If you trust `pass-cli`, the additional risk added by Protonify is just "a Flutter app that runs a subprocess and renders the JSON output."

## Features

- Browse and search all your Proton Pass vaults and items
- View logins, notes, credit cards, identities, aliases, and SSH keys
- Create and edit items directly from the app
- Copy passwords, usernames, and other fields with one click
- Menu bar mode -- run Protonify as a status bar icon with no Dock presence
- Light and dark theme support
- Transparent native titlebar with drag-to-move

## Download

### From Releases

Download the latest `Protonify-macOS.zip` from the [Releases](../../releases) page, unzip it, and drag **protonify.app** into your Applications folder.

> **Note:** The app is not signed with an Apple Developer certificate. After unzipping, macOS may say the app is "damaged". To fix this, run the following in Terminal:
> ```bash
> xattr -cr /Applications/protonify.app
> ```
> Then right-click the app, choose **Open**, and click **Open** in the dialog. You only need to do this once.

### Build from source

Requires [Flutter](https://docs.flutter.dev/get-started/install) (3.11+) and Xcode.

```sh
git clone https://github.com/your-username/protonify.git
cd protonify
flutter build macos --release
```

The built app will be at `build/macos/Build/Products/Release/protonify.app`.

## Prerequisites

Protonify requires the [Proton Pass CLI](https://proton.me/pass/download) (`pass-cli`). The app will guide you through setup if it's not detected.

```sh
brew install protonpass/tap/pass-cli
pass-cli login
```

Alternatively, download `pass-cli` manually from [proton.me/pass/download](https://proton.me/pass/download) and place it at `~/.local/bin/pass-cli`.

## Usage

- **Search** -- Use the search bar at the top to filter items by title, username, or URL
- **Categories** -- Click a category in the left sidebar to filter by item type
- **Create** -- Click the `+` button in the item list header to add a new item
- **Edit** -- Click the pencil icon in the detail view to edit an existing item
- **Menu bar mode** -- Open Settings (gear icon) and toggle "Menu bar mode" to move the app from the Dock to the menu bar. Left-click the icon to show/hide the window; right-click to quit.

## License

[MIT](LICENSE)

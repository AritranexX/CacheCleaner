# CacheCleaner

CacheCleaner finds cache files larger than 20 MB on your whole drive and erases the ones you select. It is free and local. It has no account, no network calls and no tracking.

It comes as two separate native builds:

- **macOS:** a native SwiftUI app. No Electron, no third-party packages.
- **Windows:** an Electron app with its own Windows safety rules.

Both builds use the same idea: only real cache locations can become candidates, the cutoff is 20 MB, and every item is checked again right before it is erased.

## Download

Get all files from the [latest release](https://github.com/AritranexX/CacheCleaner/releases/latest).

| System | File | Notes |
| --- | --- | --- |
| macOS 14+ (Apple silicon) | [CacheCleaner-1.0.0-macOS-arm64.zip](https://github.com/AritranexX/CacheCleaner/releases/download/v1.0.0/CacheCleaner-1.0.0-macOS-arm64.zip) | ZIP with `CacheCleaner.app` (1.7 MB) |
| Windows 10/11 (x64) | [CacheCleaner-1.0.0-Windows-x64-Portable.exe](https://github.com/AritranexX/CacheCleaner/releases/download/v1.0.0/CacheCleaner-1.0.0-Windows-x64-Portable.exe) | One file, no install (110 MB) |
| Windows 10/11 (x64) | [CacheCleaner-1.0.0-Windows-x64.zip](https://github.com/AritranexX/CacheCleaner/releases/download/v1.0.0/CacheCleaner-1.0.0-Windows-x64.zip) | ZIP with `CacheCleaner.exe` (159 MB) |
| Windows signing | [CacheCleaner-Local-CodeSigning-Certificate.crt](https://github.com/AritranexX/CacheCleaner/releases/download/v1.0.0/CacheCleaner-Local-CodeSigning-Certificate.crt) | Public part of the local signing certificate |

The builds are not signed by a paid, trusted certificate. macOS uses ad-hoc signing. Windows uses a local self-signed certificate. See [Signing](#signing).

## What it does

- Scans every folder on the whole drive (all fixed drives on Windows).
- Lists caches whose size on disk is more than 20,000,000 bytes (decimal 20 MB, the Finder style).
- Finds cache items that are already in the Trash (macOS) or Recycle Bin (Windows).
- Erases selected items permanently in one action. Items do not go to the Trash or Recycle Bin.
- Shows progress and lets you stop the scan at any time.
- Erases only the items that are visible in the current list and selected by you.

## Safety rules

### Both systems

- Candidates come only from known cache locations. A folder is never a candidate just because its name contains "cache".
- These are never scanned as caches: system folders, program folders, app bundles and packages, credentials and keys (`.ssh`, `.gnupg`, `.aws`, Keychains, Windows Credentials), mail, messages, photos, browser data, cloud sync folders (iCloud Drive, OneDrive, Dropbox, Google Drive), version control folders (`.git`, `.svn`, `.hg`) and other user profiles.
- A symlink is never followed or erased.
- Before each erase, the app checks the item again: path, type, parent folder, owner and permissions. If the item changed after the scan, the app refuses it.
- The app needs no administrator rights. Items that need admin rights are not offered.
- Nothing is sent over the network.

### macOS only

- Discovery starts from cache containers such as `~/Library/Caches`, `/Library/Caches`, app `Caches` folders, developer caches (`DerivedData`, `.gradle`, `.cargo/registry/cache`, `.bun/install/cache`, `CoreSimulator/Caches`, `__pycache__`, `.pytest_cache`, `.mypy_cache`, `.ruff_cache`, `.parcel-cache`, `_cacache`) and `~/.Trash`.
- Shared containers offer their direct children, not the container itself.
- Root-owned items are not offered.
- The app is sandbox-free and uses the standard macOS privacy permissions. Grant Full Disk Access in System Settings to let the scan see more folders.

### Windows only

- Scans every fixed drive. Candidates come from cache-named folders under the current user's `AppData` (`Local`, `Roaming`, `LocalLow`), direct children of `%LOCALAPPDATA%\Microsoft\Windows\INetCache`, the known developer cache folders listed above, standalone `*.cache` files in the user profile, and cache-named Recycle Bin items.
- Recycle Bin items are read from the `$I` record files and paired with their `$R` data.
- Windows itself, `Program Files`, `ProgramData`, other users' profiles, `Packages`, WebCache, Credentials, Protect, Crypto, Certificates, Vault and the cloud folders are never scanned.
- The scan does not cross drive boundaries.

## Install and use

### macOS

1. Download `CacheCleaner-1.0.0-macOS-arm64.zip` and open it. You get `CacheCleaner.app`.
2. Move `CacheCleaner.app` to Applications.
3. The first time, right-click the app and choose **Open**, then **Open** again. macOS asks this because the app is ad-hoc signed, not notarized.
4. Click **Scan**. Select the caches you want to remove. Click **Erase** and confirm.

The app needs macOS 14 (Sonoma) or newer and an Apple silicon Mac.

### Windows

1. Download `CacheCleaner-1.0.0-Windows-x64-Portable.exe` and run it, or open the ZIP and run `CacheCleaner.exe`.
2. Windows SmartScreen can show "Windows protected your PC" because the certificate is self-signed. Click **More info**, then **Run anyway**.
3. Click **Scan**. Select the caches you want to remove. Click **Erase** and confirm.

Erase is permanent. Check your selection before you confirm.

## Signing

| System | Signature |
| --- | --- |
| macOS | Ad-hoc signature (`codesign --sign -`). It keeps the bundle valid on the local Mac. It is not an Apple Developer ID and the app is not notarized. |
| Windows | Authenticode SHA-256 signature with a local self-signed certificate (`CN=CacheCleaner Local Build`). The certificate chain is not trusted by Windows by default. |

The public certificate is in the release assets and in `windows/signing/cachecleaner-local.crt`. The private key is not in this repository.

To check the Windows signature on Windows:

```powershell
Get-AuthenticodeSignature .\CacheCleaner.exe | Format-List Status, StatusMessage, SignerCertificate
```

The status shows `UnknownError` or "not trusted" until you trust the certificate yourself.

## Verify downloads

SHA-256 checksums for version 1.0.0:

| File | SHA-256 |
| --- | --- |
| `CacheCleaner-1.0.0-macOS-arm64.zip` | `de8694e185c72fdce0d628ceee3dbc61c8065b5dfd584eef72931f551740abf1` |
| `CacheCleaner-1.0.0-Windows-x64-Portable.exe` | `4a86aeefd3a0efc4a80f21aa3d8042c79fd370cbb8c48fa49fb23d5e3a05c3d0` |
| `CacheCleaner-1.0.0-Windows-x64.zip` | `97560f1d770ac4a45434d193d9b29ffc97ff7c11c891e8319742f2bb63c47a7d` |
| `CacheCleaner-Local-CodeSigning-Certificate.crt` | `d9361b80806e541bdbd5894328d6b0b80364cc130f178d98c9ae70a525925ac3` |

On macOS:

```bash
shasum -a 256 CacheCleaner-1.0.0-macOS-arm64.zip
```

On Windows:

```powershell
Get-FileHash .\CacheCleaner-1.0.0-Windows-x64-Portable.exe -Algorithm SHA256
```

## Build from source

### macOS

Needs macOS 14+, the Swift 5.9+ command line tools and the built-in tools `codesign` and `iconutil`. Xcode is not needed.

```bash
./scripts/build-app.sh
open dist/CacheCleaner.app
```

The script builds the release binary and assembles `dist/CacheCleaner.app`. To make the release ZIP:

```bash
ditto -c -k --keepParent dist/CacheCleaner.app CacheCleaner-1.0.0-macOS-arm64.zip
```

Run the core checks:

```bash
swift run CacheCleanerCoreChecks
```

The checks cover cache grouping, the 20 MB cutoff, exclusions, permanent erase, symlink and parent swaps, progress, cancellation and Trash handling.

### Windows

Needs Node.js and npm. The app uses Electron 45 and electron-builder 26.

```bash
cd windows
npm install
npm start          # run the app
npm test           # core checks
```

Build and sign the Windows files (these commands also work on macOS):

```bash
CSC_IDENTITY_AUTO_DISCOVERY=false ./node_modules/.bin/electron-builder --win --x64 --dir
CSC_IDENTITY_AUTO_DISCOVERY=false ./node_modules/.bin/electron-builder --win portable --x64 --prepackaged dist-win/win-unpacked

osslsigncode sign -certs signing/cachecleaner-local.crt -key signing/cachecleaner-local.key \
  -n "CacheCleaner" -i "https://cachecleaner.local" -h sha256 \
  -in dist-win/win-unpacked/CacheCleaner.exe -out dist-win/win-unpacked/CacheCleaner.exe.signed
```

The Windows core checks cover safe locations and exclusions, the 20 MB cutoff, progress and cancellation, permanent erase and protected paths, symlink swaps, Recycle Bin records and byte formatting.

## What was tested

- macOS core checks: 97 checks, 0 failures.
- macOS real read-only scan: 670,765 folders and 4,002,639 entries in 56.3 seconds. It found 5,623 candidates and 13 items over 20 MB, all inside the home folder. All passed the pre-erase check.
- macOS UI: 9 rendered snapshot states, reviewed by eye from files (no live click-through).
- Windows core checks: 8 tests, 0 failures, run on macOS with Windows-style path fixtures.
- Windows UI: 9 rendered snapshot states from the Electron runtime on macOS, reviewed by eye.
- Windows portable EXE and ZIP: file type, ZIP integrity and signature digests checked on macOS.

Not tested: the Windows build was not run on a real Windows machine. The Windows Recycle Bin path was tested with fixtures only. Available signing: self-signed and ad-hoc only.

## Repository layout

```
.
├── Package.swift              macOS Swift package (core, UI, app, checks)
├── Sources/
│   ├── CacheCleaner/          macOS app entry point
│   ├── CacheCleanerCore/      scan rules, scanner, deleter
│   └── CacheCleanerUI/        SwiftUI interface
├── Checks/                    macOS core checks and UI snapshots
├── Resources/                 Info.plist and AppIcon.icns
├── scripts/build-app.sh       macOS bundle build script
└── windows/
    ├── main.js                Electron main process and IPC
    ├── preload.js             safe bridge to the UI
    ├── core/                  Windows rules, scanner, deleter, Recycle Bin
    ├── renderer/              HTML, CSS and UI logic
    ├── test/                  Windows core tests
    ├── tools/snapshot.js      UI snapshot tool
    ├── build/                 Windows icons
    └── signing/               Local public certificate (private key is not included)
```

Build output (`dist/`, `windows/dist-win/`, `windows/node_modules/`) is not stored in this repository. Releases hold the ready-to-run files.

## License

MIT. See [LICENSE](LICENSE).

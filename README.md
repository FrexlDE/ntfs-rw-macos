# NTFS-RW for macOS

**English** · [Deutsch](README.de.md) · [MIT license](LICENSE)

Mount external NTFS drives for writing on a Mac, copy files and compare each copy byte for byte with the original. Use the Mac app, start a transfer from Finder or run the command-line tool.

**1.7.0 · Experimental** · Apple silicon and Intel · macOS 12 deployment target

[Setup](#setup) · [Language](#language) · [First transfer](#first-transfer) · [Finder](#finder) · [Command line](#command-line) · [Troubleshooting](#troubleshooting)

> [!WARNING]
> Back up important data first. Use a spare drive for your first test. Power loss, driver errors or disconnecting during a write can damage the file system. Wait for **Drive ejected** before unplugging. Quitting the app leaves mounted volumes connected.

![NTFS-RW showing an external memory card, the language selector and the actions to copy files or enable write access](docs/preview.png)

*Preview with sample data. After downloading the project, open [NTFS-RW-Vorschau.html](NTFS-RW-Vorschau.html) locally to explore the interface without accessing a drive.*

## Setup

The default configuration combines [FUSE-T](https://www.fuse-t.org/) with [NTFS-3G](https://github.com/tuxera/ntfs-3g). It requires no kernel extension, changes to System Integrity Protection or edits to `/etc/fstab`. The app uses Swift, AppKit and a local WebKit interface.

You need compatible Apple Command Line Tools and, for the package commands below, [Homebrew](https://brew.sh/). Check whether the current dependencies support your macOS version. On Apple silicon, run Terminal natively.

### 1. Check your installation

Clone this repository or choose **Code → Download ZIP** and extract the archive. Open Terminal in the project directory containing `ntfs-rw.sh`. Run each command as your regular user. The tools request administrator approval when needed.

```bash
chmod +x ntfs-rw.sh build-driver.sh GUI-erstellen.command
./ntfs-rw.sh list
./ntfs-rw.sh doctor
```

Drive detection works before you install the driver. If `doctor` reports a working driver, skip to step 3.

### 2. Install the driver once

Run `xcode-select -p`. If it fails, run `xcode-select --install` and finish installing the Apple tools first. Run these commands one at a time and stop if any step fails.

```bash
brew install pkgconf
brew install --cask fuse-t
./build-driver.sh fuse-t
./ntfs-rw.sh doctor
```

The build script downloads [NTFS-3G 2026.12.17](https://github.com/tuxera/ntfs-3g/releases/tag/2026.12.17) over HTTPS, verifies its SHA-256 digest before extraction and builds it locally. It installs `ntfs-3g` and `ntfs-3g.probe` under `/Library/NTFS-RW-fuse-t/`. It stops if that directory already exists. Use `./build-driver.sh --build-only` to test compilation without installing the tools.

### 3. Build the Mac app

```bash
./GUI-erstellen.command
```

Alternatively, open **App-erstellen.applescript** in Script Editor, click ▶ and select the project folder. Move **NTFS-RW.app** to **Applications** and open it there. Skip this step for CLI-only use.

The build creates a locally signed, ad hoc app. Apple has not notarized it. Stop if a checksum or signature check fails or macOS reports malware. Verify the source and review [Apple’s guidance](https://support.apple.com/en-us/102445). Keep Gatekeeper enabled.

## Language

Use **Language / Sprache** in the sidebar. Choose **System**, **English** or **Deutsch**. The app remembers your choice on this Mac and updates the interface without remounting the drive. **System** selects German when German is the primary language and English otherwise.

Finder services and macOS permission prompts follow the system language. The build scripts, CLI and supporting guides are in German. The log preserves diagnostic output from the CLI, macOS and the driver.

## First transfer

1. Connect a backed-up external NTFS drive. Check its size, device ID and volume UUID. **Preview steps** shows the planned operation without changing the mount.
2. Choose **Copy files** and select a small local file with a unique name. Approve only the expected macOS prompts. The app tests write access with a temporary file.
3. Choose **Volume root** or **Choose folder …**. For volumes with a UUID, the app remembers the relative destination separately for each drive.
4. Wait for **Copy verified**, close open files and click **Eject**. Reconnect the drive and check the copy before deleting the original.

The app verifies contents in a temporary directory on the drive, then places the verified files in the chosen folder without replacing existing files. It removes the empty temporary directory on success. If a transfer stops, files may remain in both locations. Keep the originals and check the paths in the log.

**Scope** · The copy tool transfers regular files. It omits Finder tags, timestamps and other Mac metadata. Compress folders in Finder first. The tool cannot unlock BitLocker volumes.

## Finder

Enable write access in the app first. Finder services require a drive with a unique volume UUID.

| Goal | Action |
| --- | --- |
| Save a destination | Select a folder on the drive, then choose **Finder → Services → NTFS-RW – Remember Destination**. |
| Copy selected files | Select files on your Mac, then choose **Finder → Services → NTFS-RW – Copy Files** and confirm the destination. |
| Drag and drop | Drop files onto the **NTFS-RW app icon** in the Dock and choose a destination. |

Dropping files directly into a drive window uses Finder’s own copy operation. If Finder reports that a file with an empty name already exists, cancel, check for partial or zero-byte files and use the app or its Finder service. The optional Finder compatibility setting applies only to a new FUSE-T mount and may create extra `._` files.

## Command line

Run `./ntfs-rw.sh list` first. Device IDs can change when you reconnect a drive. Replace both example values with the current ID and UUID. The dry run only prints the plan.

```bash
VOL=disk4s1
UUID='REPLACE-WITH-VOLUME-UUID'
./ntfs-rw.sh mount "$VOL" --expect-uuid "$UUID" --dry-run
```

After reviewing the plan, run `./ntfs-rw.sh mount "$VOL" --expect-uuid "$UUID"` to mount the volume and perform a write test.

| Command | Effect |
| --- | --- |
| `./ntfs-rw.sh test "$VOL" --expect-uuid "$UUID"` | Repeat the write test on a managed volume. |
| `./ntfs-rw.sh copy "$VOL" --choose --expect-uuid "$UUID"` | Choose a file, copy and verify it. The CLI keeps the import folder. |
| `./ntfs-rw.sh unmount "$VOL" --expect-uuid "$UUID"` | Unmount the selected volume. |
| `./ntfs-rw.sh eject "$VOL" --whole-disk --expect-uuid "$UUID"` | Eject the entire external drive, including its other volumes. |

See the [German CLI guide](CLI-Handbuch.md) for all commands, status values, driver maintenance and the optional macFUSE backend.

## Troubleshooting

| Symptom | Next step |
| --- | --- |
| **Mounted RW** | Run **Write test** to check actual file operations. |
| **Status unclear** or **Mount not yet confirmed** | Keep the drive connected and press ⌘R. Avoid a second mount attempt. |
| **Operation not permitted** | Check the log for the failing process. Review removable volume access under **Privacy & Security → Files & Folders**. FUSE-T can also trigger a network volume prompt. |
| **Resource busy** | Close files, Quick Look, Finder windows and Terminal sessions using the drive. Retry ejection without forcing it. |
| Windows hibernation explicitly reported | Resume Windows, save your work, fully shut down Windows and safely eject the drive. An access denial alone does not establish hibernation. |

Remove personal paths, volume names and UUIDs before sharing logs. See [security guidance](SECURITY.md) and [detailed troubleshooting](docs/Fehlerhilfe.md) in German.

## Development and testing

Run `./scripts/check.sh` for shell syntax and package consistency, `node tests/gui.test.cjs` for UI tests and `bash tests/smoke.sh` on Linux for 194 simulated CLI cases. The native macOS build and real-device validation are still pending for this release. Test delayed mounts, both destination modes, duplicate names and safe ejection before relying on the app.

[Build and release checklist in German](CONTRIBUTING.md) · [Changelog](CHANGELOG.md)

The SHA-256 digest of `GUI-erstellen.command` for this release is `a249fb31028432286bbfb1d6dea4eb80cbbe8cb44b03e1db8ac0fc361454c584`. The included hashes check consistency within a download. They cannot establish who published it.

## License

The original NTFS-RW project code is available under the [MIT License](LICENSE). Keep the copyright and permission notice with copies or substantial portions of the software.

[NTFS-3G](https://github.com/tuxera/ntfs-3g), [FUSE-T](https://www.fuse-t.org/) and [macFUSE](https://macfuse.io/) are separate projects governed by their own licenses. This repository does not include their driver binaries or installers.

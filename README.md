# Walid's Tidal Downloader

<p align="center">
  <img src="Assets/AppIcon.png" width="128" alt="Walid's Tidal Downloader">
</p>

<h3 align="center">A native macOS music discovery and downloader application.</h3>

<p align="center">
  Built with SwiftUI · Apple Silicon · Embedded Audio Engines
</p>

---

## Overview

Walid's Tidal Downloader is a native macOS application designed to provide
a modern interface for discovering music, browsing artists and albums,
managing downloads and handling audio metadata.

The application combines a native SwiftUI interface with an embedded
Python-based audio engine, FFmpeg and custom metadata modules.

## Screenshots

### Main Interface

![Main Interface](Assets/Screenshots/01-main-interface.png)

### Music Search and Discovery

![Music Search](Assets/Screenshots/02-music-search.png)

### Download Interface

![Download Interface](Assets/Screenshots/03-download-interface.png)

---

## How to Use

### Download an Artist's Entire Catalogue

1. Open Walid's Tidal Downloader.
2. Navigate to Music Discovery.
3. Search for the artist you want.
4. Open the artist's discography.
5. Select the option to download the entire available catalogue.
6. The application collects the available albums, EPs and singles.
7. Review the selected catalogue and download settings.
8. Start the download.
9. Monitor the overall progress and individual tracks in the download queue.

You can also browse the discography and select individual albums
or tracks instead of downloading the entire catalogue.

Existing duplicate-track protection helps avoid downloading tracks
that are already present in your collection.

## Features

### Music Discovery

- Search for tracks, albums and artists.
- Browse album artwork and music information.
- Explore artist discographies.
- Download an artist's entire available discography.
- Collect and download complete artist catalogues, including albums,
  EPs and singles.
- Browse and process large discographies with pagination.

- View available releases and tracks.
- Recent search history.
- Stereo-only track filtering.
- Select individual tracks or multiple tracks.
- Download complete albums.

### Audio Quality

Choose between four available quality settings:

| Setting | Description |
|---|---|
| Max | Highest available quality |
| High | High quality |
| Normal | Standard quality |
| Low | Reduced data usage |

The actual available quality depends on the source and account
entitlements.

### Artwork and Metadata

- Embedded album artwork.
- Automatic lyrics integration.
- Audio metadata tagging.
- Explicit metadata handling.
- FLAC-specific metadata support.
- Custom metadata processing.
- Duplicate-track protection.

### Download Management

- Persistent download queue.
- Download progress monitoring.
- Download speed display.
- Individual and multiple track downloads.
- Completion and error reporting.
- Queue state persistence.
- Download retry and recovery handling.

### Audio Engine Management

The application includes integrated audio engines:

| Component | Bundled version |
|---|---|
| tiddl | 3.4.4 |
| Python | 3.13.13 |
| FFmpeg | 9.0.2 |
| FFprobe | 9.0.2 |

Additional functionality:

- Built-in tiddl updater.
- FFmpeg and FFprobe updater.
- Release verification.
- Engine version tracking.
- Startup engine recovery.
- Embedded portable Python runtime.
- Custom audio processing modules.

---

## System Requirements

| Requirement | Minimum |
|---|---|
| Operating system | macOS 14 Sonoma |
| Processor | Apple Silicon |
| Architecture | ARM64 |
| RAM | 4 GB recommended |
| Storage | 500 MB free space recommended |
| Network | Internet connection |

**Compatibility:** The current build targets Apple Silicon Macs.
Intel Macs and Windows are not currently supported.

The application bundles its own Python, FFmpeg and FFprobe runtimes.

---

## Installation

1. Download the latest DMG from the GitHub Releases section.
2. Open the downloaded DMG.
3. Drag Walid's Tidal Downloader into Applications.
4. Launch the application.
5. Complete the Tidal authentication process.

macOS may display a security warning because the current
application is locally signed rather than Developer ID notarized.

---

## Building from Source

### Requirements

- macOS 14 or later.
- Apple Silicon Mac.
- Xcode and Command Line Tools.
- Swift 5.9 or later.
- Git.

### Clone the repository

```bash
git clone https://github.com/walidelkendoudi/walids-tidal-downloader
cd tiddl-mac-swift
```

### Build

```bash
chmod +x build.sh
./build.sh
```

The build script:

1. Compiles the Swift application in release mode.
2. Creates the macOS application bundle.
3. Embeds FFmpeg and FFprobe.
4. Embeds the portable Python runtime.
5. Integrates the audio engine and custom modules.
6. Configures application metadata and artwork.
7. Signs and verifies the application bundle locally.

The resulting application is created in:

```text
dist/Walid's Tidal Downloader.app
```

### Create a DMG

The stable release packaging script is maintained separately.
The release DMG is distributed through GitHub Releases.

---

## Project Structure

```text
.
├── Assets/
│   ├── AppIcon.png
│   ├── AppIcon.icns
│   └── Screenshots/
├── Sources/
│   └── TiddlMac/
├── vendor/
│   ├── custom/
│   ├── ffmpeg/
│   ├── ffmpeg-security/
│   ├── python-runtime/
│   └── updater/
├── Package.swift
├── Info.plist
├── build.sh
├── README.md
└── .gitignore
```

---

## Technologies

- Swift
- SwiftUI
- AppKit
- Python 3.13
- tiddl
- FFmpeg
- FFprobe

---

## Third-Party Software

This project incorporates third-party software and dependencies.

Their respective licenses and redistribution requirements must be
reviewed before redistribution.

See `THIRD_PARTY_NOTICES.md` for applicable acknowledgements and licenses.

---

## Privacy and Security

- The application uses an embedded audio runtime.
- Engine updates use dedicated updater scripts.
- Download processing is performed locally.
- Tidal authentication is required for connected services.

Network communication is necessary for authentication, catalog access,
and retrieving authorized audio and metadata.

---

## Disclaimer

Walid's Tidal Downloader is an independent third-party project.
It is not affiliated with, endorsed by, or sponsored by TIDAL or its
parent companies.

Users are responsible for complying with applicable copyright laws,
service terms and licensing restrictions.

Use only content you are authorized to access and download.

---

## Release Information

**Current release:** v1.0.0

**Release channel:** Stable

**Distribution:** macOS DMG

**Repository visibility:** Public

---

<p align="center">
  Made with SwiftUI for macOS.
</p>

# AliPlay

**AliPlay** is a lightweight, fast, native Swift + SwiftUI local video player for iPhone (designed for iPhone 13 first) and iPad running **iOS 26.0+**, built with Apple's native Liquid Glass interface and original branding.

---

## What AliPlay Does — and Does Not Do

### What AliPlay Does
- **Instant in-place playback from iOS Files**: Open a video with *Open With* or *Always Open With* and play immediately without copying the file into the app sandbox.
- **Bit-exact original quality**: Never transcodes, re-encodes, or downgrades resolution, bitrate, frame rate, HDR transfer characteristics, or audio streams.
- **Dual-engine architecture behind one native UI**:
  - **AVFoundation (`AVPlayer`)** for natively supported MP4 / M4V / MOV (H.264, HEVC/H.265 10-bit, AAC, AC-3, E-AC-3, ALAC, MP3, PCM) with native VideoToolbox hardware decoding, HDR10 / HLG / supported Dolby Vision, Picture in Picture, AirPlay, background audio, and lock-screen controls.
  - **libmpv (`MPVKit` 1.1.1 LGPL — mpv v0.42.0 + FFmpeg n9.1 + MoltenVK + libplacebo + libass + HarfBuzz + FriBidi + libdav1d + libdovi)** for MKV, AVI, WebM, TS, M2TS, MTS, WMV, FLV, RMVB, OGV, DivX, VOB, MPG/MPEG, 3GP, MXF, WTV, ISO, non-native codecs (AV1, VP9, MPEG-2, MPEG-4 ASP/DivX/Xvid, VC-1, WMV, MJPEG, DTS, DTS-HD MA, Dolby TrueHD, FLAC, Opus, Vorbis, WMA), and styled/RTL subtitles.
- **Content probing & automatic fallback**: Inspects actual container bytes and tracks (not just the filename extension) and automatically falls back from AVFoundation to libmpv while preserving position, speed, and language preferences.
- **Single file, multi-file, and folder playlists**: Pick one file, multiple files, or an entire folder (naturally sorted by filename) with Previous/Next, Autoplay Next, and Loop Off / One / All.
- **Continue Watching / Recents**: Clean 16:9 thumbnail cards (async, cancellable, 50 MB LRU disk cache), search, sort by Recent or Name, Grid/List view, per-file resume position, watched state, track/speed/subtitle memory, and security-scoped bookmark refresh.
- **Arabic RTL & legacy subtitle support**: Automatic sidecar matching (`.srt`, `.ar.srt`, `.ara.srt`, `.en.srt`, `.ass`, `.ssa`, `.vtt`, `.sub`, `.sup`, `.idx`), manual subtitle import, proper Arabic shaping & RTL rendering via HarfBuzz/FriBidi/libass, UTF-8 first with automatic **Windows-1256** fallback.
- **Native iOS 26 Liquid Glass & full localization**: Real iOS 26 `glassEffect` + `GlassEffectContainer` HUD controls, English & Arabic (`ar`) String Catalog localization, Dynamic Type up to AX5, VoiceOver, Light/Dark, Reduce Motion, Reduce Transparency, and Increase Contrast.
- **Shortcuts / App Intents**: Built-in *Open Video* and *Continue Watching* shortcuts without app extensions or paid entitlements.

### What AliPlay Does NOT Do
- **No accounts, servers, streaming hubs, or cloud sync** (local & Files-coordinated iCloud Drive files only).
- **No analytics, telemetry, tracking, ads, or Firebase**.
- **No paid Apple entitlements** (no iCloud capability, Push Notifications, App Groups, or Sign in with Apple).
- **No copying videos into the app container** just to play them.

---

## Download & Install (`AliPlay-unsigned.ipa`)

AliPlay's Bundle Identifier is permanently **`com.ali.aliplay`** so updates, saved playback history, and your iOS Files *"Always Open With"* choices survive SideStore / LiveContainer refreshes.

### 1. Download the Unsigned IPA from GitHub Actions
1. Open the repository's **Actions** tab on GitHub (`Build & Verify iOS IPA`).
2. Click the newest green (`success`) workflow run on `main`.
3. Under **Artifacts**, download **`AliPlay-unsigned-ipa`**.
4. Unzip the downloaded archive to extract **`AliPlay-unsigned.ipa`**.

### 2. Install & Resign with SideStore (or LiveContainer)

#### Option A: SideStore
1. Transfer `AliPlay-unsigned.ipa` to your iPhone (Files app / AirDrop / iCloud Drive).
2. Open **SideStore** on your iPhone (with your local StosVPN/WireGuard loopback active as required by SideStore).
3. Tap **My Apps** → **`+`** → select **`AliPlay-unsigned.ipa`**.
4. SideStore signs the IPA with your free Apple ID and installs **AliPlay**.

#### Option B: LiveContainer (Recommended if you are short on free signing slots)
1. Install **LiveContainer** via SideStore once.
2. Inside **LiveContainer**, tap **`+`** → import **`AliPlay-unsigned.ipa`**.
3. Launch **AliPlay** from LiveContainer (note: iOS Files *"Always Open With"* direct registration works best when installed as a standalone app in SideStore; inside LiveContainer, use AliPlay's in-app **Open Video** / **Open Folder** picker).

### SideStore Signing-Slot & Weekly Refresh Cost (Plainly Stated)
With a **free Apple ID**, Apple enforces these platform limits:
- **3 active signed apps maximum** on your device at once — SideStore itself consumes 1 slot, leaving **2 free slots** (AliPlay uses **1 slot** and **1 App ID**, with **0 app extensions** so it never wastes extra App IDs!).
- **10 App IDs per rolling 7-day window** (AliPlay uses only 1 App ID total: `com.ali.aliplay`).
- **7-day expiration**: Free signing certificates expire every 7 days. You must tap **Refresh All** inside SideStore (or use a Shortcuts automation on Wi-Fi) at least once every 7 days so AliPlay continues launching. Your saved Recents, settings, and Files default-handler choices stay intact across refreshes as long as the bundle ID remains `com.ali.aliplay`.

---

## Opening Videos from iOS Files & Setting AliPlay as Default Player

iOS does not allow any app to set itself as the system default player programmatically — Apple requires you to choose it in the Files app once per format.

1. Open the iOS **Files** app.
2. **Touch and hold** a video file (for example, an `.mkv` or `.mp4`).
3. Tap **Get Info** → **Always Open With**.
4. Select **AliPlay**.
5. Tap **Always Open [format] Files** to confirm.
6. Repeat once for each video container you use (`.mkv`, `.mp4`, `.mov`, `.avi`, `.webm`, `.ts`, `.m2ts`, `.wmv`, `.flv`, etc.).

> **If Quick Look still intercepts the video:** Touch and hold the video in Files → tap **Open With** → turn **off** **"Preview with Quick Look"**, then select **AliPlay**.

You can also view these exact steps anytime inside **AliPlay → Settings → Set as Default Player**.

---

## Supported Formats, Engines & Honest Limitations

### Registered File Extensions (Files > Get Info > Always Open With)
- **Video containers (23)**: `mp4`, `m4v`, `mov`, `3gp`, `3g2`, `mkv`, `webm`, `avi`, `ts`, `m2ts`, `mts`, `wmv`, `flv`, `rmvb`, `rm`, `ogv`, `divx`, `vob`, `mpg`, `mpeg`, `mxf`, `wtv`, `iso`
- **External subtitles (7)**: `srt`, `ass`, `ssa`, `vtt`, `sub`, `sup`, `idx`

### Engine Matrix & Honest Limitations

| Capability | AVFoundation Engine (`MP4`/`M4V`/`MOV` native) | libmpv Engine (`MPVKit 1.1.1` LGPL — `MKV`/`AVI`/`WebM`/etc.) |
|---|---|---|
| **Hardware Decoding** | Native VideoToolbox (H.264, HEVC 10-bit) | VideoToolbox where supported (`hwdec=videotoolbox`), CPU fallback (e.g., AV1 via `libdav1d`, VP9, VC-1, MPEG-2) |
| **Picture in Picture (PiP)** | **Supported** (native `AVPictureInPictureController`) | **Not supported** on direct `CAMetalLayer`/MoltenVK path — PiP button is truthfully hidden |
| **AirPlay Video Routing** | **Supported** (native `AVRoutePickerView`) | **Not supported** for direct video routing — AirPlay button is truthfully hidden (system audio routing still works via Control Center) |
| **HDR10 & HLG** | **Native** HDR10/HLG passthrough on EDR displays (iPhone 13 OLED) | **EDR/HDR hint** (`target-colorspace-hint=yes`) + accurate `libplacebo` tone mapping fallback |
| **Dolby Vision** | **Supported** for iOS-supported DV profiles (e.g. Profile 5 / Profile 8.1/8.4 in MP4/MOV) | **Tone-mapped / RPU-decoded** via `libdovi` + `libplacebo` (no native DV hardware display pipe on MoltenVK; DV badge is only shown when confirmed by stream metadata) |
| **DTS / DTS-HD MA / TrueHD** | Not natively supported by AVFoundation → automatically routes/falls back to **libmpv** | **Decoded & downmixed** accurately via FFmpeg (`Libavcodec`) to iOS PCM output (iOS does not expose raw S/PDIF/HDMI bitstream passthrough to third-party apps) |
| **Styled & Arabic Subtitles** | Native closed captions / WebVTT / TX3G; attaching external `.srt`/`.ass` automatically transitions seamlessly to **libmpv** | Full `libass` + `HarfBuzz` + `FriBidi` (ASS/SSA styling, Arabic RTL shaping, UTF-8 + Windows-1256 fallback, PGS/SUP, VobSub, live delay `±30s`, scale, background) |
| **Background Audio & Lock Screen** | **Supported** (detaches video layer cleanly in background; full `MPNowPlayingInfoCenter` + `MPRemoteCommandCenter`) | **Supported** (sets `vid=no` in background to prevent iOS GPU termination and restores `vid=auto` on foreground; full Now Playing & remote commands) |
| **Frame Stepping (when paused)** | **Supported** (`AVPlayerItem.step(byCount:)`) | **Supported** (`frame-step` / `frame-back-step`) |

---

## Testing Guide on Your iPhone 13

### Quick First Smoke Test (2 minutes)
1. **One small MP4** (H.264 + AAC): Open from Files → confirm immediate in-place playback on `AVFoundation`, tap PiP, tap AirPlay, scrub, pause/play, kill app, reopen from Recents to confirm resume.
2. **One small MKV**: Open from Files → confirm automatic selection of `libmpv`, inspect Track Sheet (Audio/Subtitles/Chapters/Speed), test double-tap ±10s, swipe scrub, brightness/volume swipes, long-press 2×, Lock/Unlock, and Rotate.

### Full Real-Device Verification Matrix
1. **HEVC 10-bit HDR10 / Dolby Vision MP4/MOV**: Verify verified HDR badge (never faked on SDR) and smooth 60 fps playback on iPhone 13 OLED.
2. **MKV with HEVC + DTS / DTS-HD MA / TrueHD + Arabic ASS subtitles**: Verify clean audio decode/downmix, crisp styled Arabic RTL shaping, and track switching.
3. **AVI (MPEG-4 ASP / DivX / Xvid + MP3/AC-3)**: Verify libmpv playback and A/V sync.
4. **WebM (VP9 + Opus)**: Verify libmpv playback and seeking.
5. **External subtitles (`.srt`, `.ar.srt`, Windows-1256 Arabic `.srt`)**: Place matching subtitle beside video OR import manually via Track Sheet → confirm UTF-8 and Windows-1256 Arabic render properly right-to-left, and test subtitle delay (`±0.25s`), size (Small/Medium/Large), and background on/off.
6. **Very large local file (5 GB+ MKV/MP4)**: Verify instant startup without copying into app storage (check iPhone Storage → AliPlay size stays tiny).
7. **Cold launch & warm launch from Files**: Force-quit AliPlay, tap video in Files → verify direct launch into Player with zero Home flash and no duplicate player.
8. **Resume after app termination**: Play past 15s, swipe-kill AliPlay, reopen from Recents → verify exact resume timestamp, plus **More → Start Over**.
9. **Picture in Picture & Background Audio**: Test PiP on MP4 (`AVFoundation`) and background audio + lock-screen controls on both MP4 and MKV (verify iOS does not kill libmpv in background).
10. **Rotation, Aspect & Pinch-Zoom**: Test Rotate button, Fit / Fill / Crop-Zoom, two-finger pinch zoom (1×–3×) + pan, and Lock Controls.
11. **Folder & Multi-File Playlist**: Tap **Open Folder** on a folder containing `Episode 1`, `Episode 2`, `Episode 10` → verify natural order, Previous/Next buttons, Autoplay Next, and Loop Off/One/All.
12. **Failure recovery**: Test a zero-byte file, corrupt file, deleted Recent item, and iCloud-evicted file (not yet downloaded) → verify clear human error message with Retry or iCloud download progress (never a silent black screen or crash).

---

## Architecture & Build Decisions

- **Project Source of Truth**: [`project.yml`](project.yml) (XcodeGen 2.49.1); `.xcodeproj` is generated cleanly in CI and never hand-edited.
- **Pinned Dependency**: Official [`mpvkit/MPVKit`](https://github.com/mpvkit/MPVKit) **LGPL** product (`MPVKit`, version `1.1.1`, commit `a92e5605ec66108cb9d11ec8e5d9165feba0b255`) with [`Package.resolved`](Package.resolved) committed.
- **Layered Liquid Glass Icon**: Native iOS 26 [`AliPlay/Resources/AppIcon.icon`](AliPlay/Resources/AppIcon.icon) compiled with `actool`, with original layered SVG sources preserved in [`Design/AppIcon/`](Design/AppIcon/).
- **Strict Quality Gates**: Swift 6 strict concurrency (`SWIFT_STRICT_CONCURRENCY: complete`) and warnings-as-errors (`SWIFT_TREAT_WARNINGS_AS_ERRORS: YES`, `GCC_TREAT_WARNINGS_AS_ERRORS: YES`) enforced in CI across `AliPlay`, `AliPlayTests`, and `AliPlayUITests`.
- **Engineering Docs**: See [`AGENTS.md`](AGENTS.md), [`PRODUCT.md`](PRODUCT.md), and [`DESIGN.md`](DESIGN.md).

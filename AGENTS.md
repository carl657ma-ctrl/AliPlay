# AGENTS.md — AliPlay Engineering Guide

This document is the permanent technical source of truth for **AliPlay**. Follow it across every stage without redesigning from scratch.

## Identity & Targets
- **App Name**: AliPlay
- **Bundle Identifier**: `com.ali.aliplay` (must remain immutable across versions so SideStore/LiveContainer refreshes, saved resume data, and iOS Files "Always Open With" associations survive updates)
- **Primary Target Device**: iPhone 13 (6.1" OLED, 60 Hz, A15 Bionic, 4 GB RAM, HDR10/Dolby Vision display)
- **Secondary Target Device**: iPad (universal `TARGETED_DEVICE_FAMILY: "1,2"`)
- **Minimum OS**: iOS 26.0 (`IPHONEOS_DEPLOYMENT_TARGET: 26.0`)
- **Build SDK**: Newest stable iOS SDK available on the GitHub Actions standard macOS runner (`macos-26` — Xcode 26.6 / `iphoneos26.5`, dynamically selecting highest stable non-RC Xcode on runner)
- **Language & Frameworks**: Native Swift 6 (`SWIFT_STRICT_CONCURRENCY: complete`) + SwiftUI + UIKit interop only where needed for video rendering, Picture in Picture, volume/brightness, and Files document picking.

## Non-Negotiable Constraints
1. **Zero external services**: No analytics, ads, accounts, cloud servers, telemetry, Firebase, or network tracking.
2. **No transcoding**: Always play local media in place at original resolution, bitrate, frame rate, HDR transfer function, and audio fidelity.
3. **No copying**: Never copy video files into the app sandbox to play them. Always access Files URLs in place via security-scoped resources (`startAccessingSecurityScopedResource()` / `stopAccessingSecurityScopedResource()`).
4. **No paid entitlements**: No iCloud capability, Push Notifications, App Groups, or Sign in with Apple. The built IPA must be unsigned and resignable by SideStore/LiveContainer using a free Apple ID.
5. **Zero dead controls**: Every visible UI control must perform a real action. If an engine cannot truly support a feature (e.g., AirPlay video routing or native PiP on libmpv without a genuine supported path), hide that control when that engine is active and document the limitation honestly.
6. **Zero compiler warnings**: Treat Swift/Clang/Xcode warnings as defects. Fix concurrency and deprecation warnings properly.
7. **IPA size budget**: Target `< 120 MB` for `AliPlay-unsigned.ipa` (report exact size after every build).
8. **Pinned dependencies**: Inspect official repository, README, `Package.swift`, releases, and demo before integrating any SPM package. Pin exact version/commit and commit `Package.resolved`.

## Architecture

### Project Generation
- **XcodeGen** (`project.yml`) is the sole source of truth for targets, build settings, schemes, and SPM dependencies.
- Never hand-edit `.xcodeproj/project.pbxproj`; regenerate with `xcodegen generate`.
- Shared scheme: `AliPlay` (builds `AliPlay` app and runs `AliPlayTests` and `AliPlayUITests`).
- `.icon` package handling: `options.fileTypes.icon.file: true` in `project.yml` so XcodeGen adds `AppIcon.icon` as a single package reference (per XcodeGen #1556) rather than flattening its inner files.

### Dual-Engine Playback Layer
Both engines conform to one unified `@MainActor protocol PlayerEngine`:
1. **`AVFoundationPlayerEngine`** (Primary for native Apple containers/codecs)
   - Preferred for MP4, M4V, MOV (and compatible 3GP/TS) containing natively decodable codecs (H.264, HEVC/H.265 including 10-bit, AAC, AC-3, E-AC-3, ALAC, MP3, PCM) without unsupported embedded subtitle formats (e.g., ASS/SSA/PGS/VobSub) when subtitles are required.
   - Provides native hardware decoding (VideoToolbox), true HDR10/HLG/supported Dolby Vision passthrough, native `AVPictureInPictureController`, native AirPlay (`AVRoutePickerView`), background audio, `MPNowPlayingInfoCenter`, and `MPRemoteCommandCenter`.
2. **`MPVPlayerEngine`** (libmpv via official `mpvkit/MPVKit` LGPL Swift Package, pinned to tag `1.1.1` / commit `a92e5605ec66108cb9d11ec8e5d9165feba0b255`, mpv v0.42.0 + FFmpeg n9.1)
   - Used for MKV, AVI, WebM, TS/M2TS/MTS, WMV, FLV, RMVB, OGV, DivX, VOB, MPG/MPEG, MXF, WTV, ISO, non-native codecs (AV1 software via libdav1d, VP9, MPEG-2, MPEG-4 ASP/DivX/Xvid, VC-1, WMV, MJPEG, DTS, DTS-HD MA, Dolby TrueHD, FLAC, Opus, Vorbis, WMA), and rich subtitles (ASS/SSA via libass + HarfBuzz + FriBidi, SRT, VTT, SUB, PGS/SUP, VobSub).
   - Video output: `vo=gpu-next`, `gpu-api=vulkan`, `gpu-context=moltenvk`, `hwdec=videotoolbox`, rendering onto a custom `CAMetalLayer` subclass (`MetalLayer`, guarding MoltenVK `1x1` drawableSize resets and dispatching `wantsExtendedDynamicRangeContent` on the main thread).
   - HDR: `target-colorspace-hint=yes` on EDR-capable displays (iPhone 13 OLED) with `libplacebo` + `libdovi` tone mapping when EDR/HDR output is unavailable. Never fabricate an HDR/Dolby badge.
   - Fallback engine if MPVKit proves impossible in CI: stable `MobileVLCKit` (only after documenting exact CI evidence).

### Probing & Automatic Fallback
- `MediaProber` inspects actual container/tracks/codecs (via `AVURLAsset` track loading and FFmpeg/header inspection in Stage 3), never relying on file extension alone.
- If `AVFoundationPlayerEngine` fails to load, reports unplayable tracks, loses an essential audio/video stream, or encounters an unsupported subtitle format, `PlaybackSessionController` automatically transitions to `MPVPlayerEngine`, preserving current playback timestamp, playback rate, and (where possible) audio/subtitle language selection.

### Files & Security-Scoped Lifecycle
- `SecurityScopedAccessToken` pairs every `startAccessingSecurityScopedResource()` call with a guaranteed balanced `stopAccessingSecurityScopedResource()` on teardown/deinit.
- Cold and warm launches from Files (`onOpenURL` / `UISceneDelegate`) route directly into the player without flashing the home screen, duplicating sessions, or copying files.
- Recents persist security-scoped bookmarks (`URL.bookmarkData(options: .minimalBookmark)` on iOS), refresh stale bookmarks automatically, and handle moved/deleted files cleanly.
- iCloud ubiquitous items are coordinated via `NSFileCoordinator` / `FileManager.startDownloadingUbiquitousItem(at:)` with explicit progress and error UI.

### Module Layout
```
AliPlay/
├── App/          # Entry point, coordinator, persisted 6 settings, App Intents
├── Core/
│   ├── Models/   # MediaFormatRegistry, PlaybackModels, MediaItem
│   ├── Engine/   # PlayerEngine protocol, AVFoundationPlayerEngine, MPVPlayerEngine, MediaProber
│   ├── Files/    # SecurityScopedAccess, BookmarkStore, FolderPlaylistBuilder, SubtitleDiscovery
│   ├── Persistence/ # RecentsStore, PlaybackStateStore, ThumbnailCache
│   └── Formatting/  # TimeFormatter, NaturalSort
├── Features/
│   ├── Home/     # HomeView, RecentCardView, EmptyHomeView
│   ├── Player/   # PlayerView, LiquidGlassHUD, TrackSheet, GestureLayer, Scrubber
│   ├── Settings/ # SettingsView (6 items max), AboutView, DefaultPlayerGuideView, LicensesView
│   └── Shared/   # LiquidGlassTokens, Accessibility helpers
└── Resources/    # Info.plist, PrivacyInfo.xcprivacy, Localizable.xcstrings, AppIcon.icon, Assets.xcassets
```

## Build & Verification Commands
```bash
# 1. Generate Xcode project from project.yml
xcodegen generate

# 2. Validate layered Liquid Glass icon bundle
./Scripts/verify-icon.sh AliPlay/Resources/AppIcon.icon

# 3. Resolve SPM dependencies (Stage 3+)
xcodebuild -resolvePackageDependencies -project AliPlay.xcodeproj -scheme AliPlay

# 4. Build unsigned Release arm64 iphoneos app
xcodebuild build \
  -project AliPlay.xcodeproj \
  -scheme AliPlay \
  -configuration Release \
  -sdk iphoneos \
  -destination 'generic/platform=iOS' \
  ARCHS=arm64 \
  ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  CODE_SIGN_STYLE=Manual \
  DEVELOPMENT_TEAM="" \
  PROVISIONING_PROFILE_SPECIFIER="" \
  SYMROOT="$PWD/build"

# 5. Package & verify unsigned IPA
mkdir -p build/Payload
cp -R build/Release-iphoneos/AliPlay.app build/Payload/
(cd build && zip -qry AliPlay-unsigned.ipa Payload)
./Scripts/verify-ipa.sh build/AliPlay-unsigned.ipa

# 6. Run Unit & UI Tests on iOS Simulator
xcodebuild test \
  -project AliPlay.xcodeproj \
  -scheme AliPlay \
  -configuration Debug \
  -sdk iphonesimulator \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

## Staged Delivery Plan
- **Stage 1**: Repo setup, `AGENTS.md`/`PRODUCT.md`/`DESIGN.md`, XcodeGen, app shell, layered Liquid Glass icon, Files document types/UTIs, CI workflow, unsigned IPA + verification + Stage 1 unit tests.
- **Stage 2**: `AVFoundationPlayerEngine`, Files open-in-place (cold/warm launch), document picker, working full-screen player, resume persistence, background audio, Picture in Picture, AirPlay, Now Playing / remote commands.
- **Stage 3**: Official `MPVKit` (LGPL `1.1.1`) integration, `MPVPlayerEngine` on `CAMetalLayer`/MoltenVK, `MediaProber` & automatic AVFoundation→libmpv fallback, multi-track audio/subtitles/chapters, external & Arabic RTL + Windows-1256 subtitles.
- **Stage 4**: Recents / Continue Watching with async capped disk thumbnails, search & sort, multi-file & folder natural-sorted playlists, gestures (double-tap, horizontal scrub, brightness/volume, pinch zoom/pan, long-press 2x), speed/aspect/lock/loop/frame-step, Settings screen, full English + Arabic localization.
- **Stage 5**: Liquid Glass polish across bright/dark/busy frames, accessibility audit (VoiceOver, Dynamic Type, Reduce Transparency/Motion, Increase Contrast), stress/leak testing (20+ open/close cycles) & failure-case handling, UI/screenshot verification against the promised-controls ledger, README, final defect audit, verified release IPA.

## Promised-Controls Ledger
Every control promised in the specification is tracked here and verified before release:

| Area | Control | Target Stage | Status |
|---|---|---|---|
| Home | Large Title ("AliPlay") | Stage 1 | Verified (UI tests + screenshots `01`–`05`, `15`, `18`, `20`) |
| Home | Primary "Open Video" button | Stage 1 (picker) / Stage 2 (play) | Verified (UI tests + screenshots `01`–`04`, `15`, `18`, `20`) |
| Home | Open Folder / Multiple Files | Stage 4 | Verified (unit tests + UI tests + screenshots `01`–`04`, `15`, `18`, `20`) |
| Home | Dismissible first-run "Set as Default Player" tip | Stage 1 | Verified (exercised dismiss + Learn More in `test01`, screenshots `01`, `02`, `15`) |
| Home | Continue Watching / Recents 16:9 thumbnail cards | Stage 4 | Verified (unit tests + screenshots `03`, `04`, `05`, `15`, `18`, `20`) |
| Home | Recents search bar | Stage 4 | Verified (unit tests + exercised typing/filter in `test02`) |
| Home | Recents sort (Recent / Name) | Stage 4 | Verified (unit tests + exercised sort/layout menu in `test02`, screenshot `05`) |
| Home | Card context menu (Play, Mark Watched/Unwatched, Remove) | Stage 4 | Verified (wired in `HomeView`, persistence mutations unit-tested) |
| Home | Empty state view | Stage 1 | Verified (screenshots `01_home_empty_light`, `02_home_empty_dark`) |
| Home | Settings navigation button | Stage 1 | Verified (exercised in `test03`, `test05`, `test06`) |
| Player Top | Back / Close button | Stage 2 | Verified (exercised + screenshots `10`, `13`, `14`, `17`, `21`) |
| Player Top | Title label | Stage 2 | Verified (screenshots `10`, `13`, `14`, `17`, `21`) |
| Player Top | Audio & Subtitles sheet button | Stage 2 / Stage 3 | Verified (exercised tap -> Track Sheet in `test04`, screenshot `11`) |
| Player Top | More menu (Start Over, Loop, Frame Step, Info) | Stage 2 / Stage 4 | Verified (exercised in `test04`, Media Info inspector sheet wired) |
| Player Centre | Play / Pause button | Stage 2 | Verified (exercised in `test04`, `test05`, `test07`) |
| Player Centre | Skip Backward 10s (`-10s`) | Stage 2 | Verified (exercised in `test04`, L->R verified in `17_arabic_rtl_player`) |
| Player Centre | Skip Forward 10s (`+10s`) | Stage 2 | Verified (exercised in `test04`, L->R verified in `17_arabic_rtl_player`) |
| Player Bottom | Current time & Remaining time (tabular) | Stage 2 | Verified (unit tests + screenshots `10`, `13`, `14`, `17`, `21`) |
| Player Bottom | Accurate scrubber with drag preview | Stage 2 | Verified (L->R + VoiceOver adjustable + screenshots `10`, `13`, `14`, `17`, `21`) |
| Player Bottom | Speed picker (0.25x–3.0x) | Stage 2 / Stage 4 | Verified (HUD button + Track Sheet in `test04`, screenshots `10`, `11`) |
| Player Bottom | Aspect mode (Fit / Fill / Crop-Zoom) | Stage 2 / Stage 4 | Verified (cycled in `test04`, screenshots `10`, `13`, `14`) |
| Player Bottom | Picture in Picture (where engine supports) | Stage 2 | Verified (AVFoundation visible; hidden on libmpv; real PiP needs physical iPhone) |
| Player Bottom | AirPlay route picker (where engine supports) | Stage 2 | Verified (AVFoundation visible; hidden on libmpv; real AirPlay needs physical iPhone) |
| Player Bottom | Lock controls toggle | Stage 4 | Verified (exercised Lock -> Unlock pill in `test04`, screenshot `12`) |
| Player Bottom | Orientation rotate button | Stage 4 | Verified (`requestGeometryUpdate` + dynamic portrait/landscape icon, screenshots `10`, `14`) |
| Player Playlist | Previous / Next track buttons (when playlist > 1) | Stage 4 | Verified (exercised in `test04` & `test07`, screenshots `14`, `21`) |
| Track Sheet | Audio section (language, title, codec, channels, checkmark) | Stage 2 / Stage 3 | Verified (screenshot `11_player_track_sheet` + VoiceOver `.isSelected`) |
| Track Sheet | Subtitles section (off/on, tracks, external picker, delay +/-, size S/M/L, background on/off) | Stage 2 / Stage 3 | Verified (`test04` + screenshot `11` + MPV sidecar unit test) |
| Track Sheet | Chapters section | Stage 2 / Stage 3 | Verified (screenshot `11_player_track_sheet`, chapter seek + haptic) |
| Track Sheet | Speed section (0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 3.0) | Stage 2 / Stage 4 | Verified (all 8 speeds in `PlaybackSpeed.allCases` + `TrackSelectionSheet`) |
| Gestures | Tap to toggle HUD (3s auto-hide) | Stage 2 | Verified (native UIKit gesture overlay + `test04`) |
| Gestures | Double-tap left/right (-10s/+10s with cumulative HUD) | Stage 4 | Verified (math unit-tested + L->R RTL feedback pills + skip accumulator) |
| Gestures | Horizontal swipe scrub with time preview | Stage 4 | Verified (axis-lock & scrub delta unit-tested + `PlayerFeedbackOverlays`) |
| Gestures | Left vertical swipe brightness | Stage 4 | Verified (axis-lock & clamping unit-tested; hardware screen brightness needs real iPhone) |
| Gestures | Right vertical swipe volume | Stage 4 | Verified (axis-lock & clamping unit-tested; hardware volume needs real iPhone) |
| Gestures | Pinch to zoom & pan | Stage 4 | Verified (zoom/pan & scaled libmpv pan unit-tested; inner-layer AVPlayer transform) |
| Gestures | Long-press temporary 2x speed | Stage 4 | Verified (wired in `PlayerGestureOverlay` + 2.0x pill in `PlayerFeedbackOverlays`) |
| Settings | 1. Resume playback toggle | Stage 1 | Verified (toggled in `test03`, screenshots `06`, `16`, `19`) |
| Settings | 2. Autoplay next video toggle | Stage 1 | Verified (asserted in `test03`, screenshots `06`, `16`, `19`) |
| Settings | 3. Background audio toggle | Stage 1 | Verified (asserted in `test03`, screenshots `06`, `16`, `19`) |
| Settings | 4. Default playback speed picker | Stage 1 | Verified (screenshots `06`, `16`, `19`) |
| Settings | 5. Subtitle size picker (Small / Medium / Large) | Stage 1 | Verified (screenshots `06`, `16`, `19`) |
| Settings | 6. Clear history and thumbnail cache action | Stage 1 / Stage 4 | Verified (asserted in `test03`, screenshots `06`, `16`, `19`) |
| Settings | Set as Default Player guide link | Stage 1 | Verified (navigated in `test03`, screenshot `07_default_player_guide`) |
| Settings | About AliPlay link (version, privacy, licenses) | Stage 1 | Verified (navigated in `test03`, screenshots `08_about`, `09_licenses`) |

## Architecture Decisions Log
- **ADR-001 (Runner & SDK)**: Use GitHub Actions `macos-26-intel` runner (`macos-26` arm64 and `xcode-27` experienced capacity-constraint queue timeouts), selecting the newest stable non-RC Xcode (`Xcode_26.6.app` / iOS 26.5 SDK) while cross-compiling `arm64` `iphoneos` binaries targeting `IPHONEOS_DEPLOYMENT_TARGET: 26.0`. Falls back dynamically to the highest stable Xcode on the runner if paths shift.
- **ADR-002 (MPVKit Pin)**: Pin official `https://github.com/mpvkit/MPVKit.git` LGPL product (`MPVKit`, NOT `MPVKit-GPL`) at exact release `1.1.1` (commit `a92e5605ec66108cb9d11ec8e5d9165feba0b255`) with `Package.resolved` committed.
- **ADR-003 (App Icon)**: Use native iOS 26 layered `.icon` package (`AliPlay/Resources/AppIcon.icon`) compiled by `actool`, with original layered SVG sources preserved in `Design/AppIcon/`.
- **ADR-004 (Document Handler Rank)**: Register all video and subtitle types with `CFBundleTypeRole: Viewer` and `LSHandlerRank: Alternate`, using Apple's system UTIs where they exist (`public.mpeg-4`, `com.apple.m4v-video`, `com.apple.quicktime-movie`, `public.avi`, `public.mpeg`, `public.3gpp`, `public.mpeg-2-transport-stream`, `public.iso-image`) and distinct `UTImportedTypeDeclarations` for containers and subtitle formats lacking standard iOS mappings (`mkv`, `webm`, `m2ts`, `mts`, `wmv`, `flv`, `rmvb`, `ogv`, `divx`, `vob`, `mxf`, `wtv`, `srt`, `ass`, `ssa`, `vtt`, `sub`, `sup`, `idx`).

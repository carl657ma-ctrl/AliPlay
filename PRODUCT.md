# PRODUCT.md — AliPlay Product Specification

## Vision
**AliPlay** is a fast, lightweight, privacy-first local video player for iPhone and iPad designed to feel like an official Apple system app with Infuse Pro-caliber local format playback—without accounts, servers, subscriptions, bloat, or file duplication.

## Target User & Primary Environment
- **Primary Device**: iPhone 13 running iOS 26.0+ (also supports iPad).
- **Distribution**: Sideloaded unsigned IPA resigned via SideStore or LiveContainer with a free Apple ID.
- **Languages**: Full English and Arabic (RTL) interface, with first-class Arabic subtitle shaping and encoding support.

## Core Jobs to Be Done
1. **Instant Play from iOS Files**: User taps a video in the iOS Files app (via Open With or Always Open With) and AliPlay launches directly into full-screen playback **in place** without copying the file, flashing the home screen, or degrading quality.
2. **Effortless Local Library Access**: Inside the app, the user can open a single video, multiple videos, or an entire folder (forming a naturally sorted playlist) and pick up where they left off via Continue Watching / Recents.
3. **Bit-Exact Local Playback**: Never transcode, re-encode, downscale, strip HDR, or alter frame rate. Play native Apple formats through AVFoundation for hardware efficiency, PiP, AirPlay, and EDR/Dolby Vision, and seamlessly play MKV/AVI/WebM/TS/DTS/TrueHD/ASS/PGS and legacy formats through libmpv.
4. **First-Class Subtitles & Tracks**: Switch audio tracks, embedded/external subtitles (auto-loading matching `.srt`, `.ar.srt`, `.ara.srt`, `.en.srt` sidecars), chapters, speed, and subtitle styling/timing effortlessly—including proper Arabic RTL rendering and Windows-1256 fallback.

## Non-Goals
- No user accounts, sign-in, subscriptions, paywalls, or ads.
- No cloud storage sync, Plex/Jellyfin/Emby/SMB/FTP/WebDAV server browsers, or remote scraping.
- No transcoding, file conversion, downloading, or copying large media into the app container.
- No analytics, crash uploaders, or third-party tracking SDKs.
- No paid Apple Developer entitlements (no iCloud containers, Push, App Groups, or extensions that consume extra SideStore App IDs).

## Success Criteria
1. **Launch & Responsiveness**: Instant cold/warm open from Files directly to playback; smooth 60 fps scrolling and HUD transitions on iPhone 13; zero UI jank during scrubbing.
2. **Format Completeness**: Registered in Files > Get Info > Always Open With for all 21 target video extensions (`mkv`, `webm`, `avi`, `ts`, `m2ts`, `mts`, `wmv`, `flv`, `rmvb`, `ogv`, `divx`, `vob`, `mpg`, `mpeg`, `mxf`, `wtv`, `iso`, `mp4`, `m4v`, `mov`, `3gp`) plus subtitle types (`srt`, `ass`, `ssa`, `vtt`, `sub`, `sup`, `idx`).
3. **Dual-Engine Reliability**: Automatic container/codec probing selects AVFoundation or libmpv accurately; AVFoundation failures fall back to libmpv while preserving position and track selections.
4. **Zero Known Defects**: Zero compiler warnings, comprehensive unit and UI screenshot verification against the promised-controls ledger, clean 20+ open/close memory/resource cycle hygiene, and graceful human-readable recovery for corrupt/missing/stale/iCloud files.
5. **Lightweight Delivery**: Unsigned `AliPlay-unsigned.ipa` verified in CI, `< 120 MB`, SideStore/LiveContainer compatible with a free Apple ID.

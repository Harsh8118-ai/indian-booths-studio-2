# Hardware Compatibility & Technical Feasibility Report — Indian Booths Studio

**Document Status:** Draft v1.0 (Assignment 1 — Task 2 & Task 3)  
**Policy:** No false hardware claims. Every integration path is classified by actual OS, SDK, and protocol availability.

---

## 1. Platform Capability Matrix (Flutter vs. Native vs. External SDK)

| Capability | Flutter (`pub.dev`) | Android (Kotlin) | iOS / iPadOS (Swift) | Windows (C++ / Win32 / FFI) |
| :--- | :--- | :--- | :--- | :--- |
| **Built-in Front/Rear Camera** | `camera` (`0.12.x`) | Camera2 / CameraX native tuning | AVFoundation native tuning | Limited WinRT webcam support |
| **External DSLR / Mirrorless (USB)** | Not available out-of-the-box | Custom USB Host OTG (`UsbManager`) + raw PTP commands (no official Canon/Nikon/Sony mobile USB SDKs) | **Restricted** (MFi program limits arbitrary USB accessory access; USB-C iPadOS still lacks official Canon/Sony mobile SDKs) | **Full Support** via manufacturer C/C++ SDKs (`EDSDK.dll`, Nikon `.md3`, Sony Camera Remote SDK) + Dart FFI |
| **External DSLR / Mirrorless (Wi-Fi)** | HTTP/Socket clients | Canon CCAPI / PTP-IP / legacy Wi-Fi APIs | Canon CCAPI / PTP-IP (Local Network permission required) | Canon CCAPI / Sony Remote SDK / PTP-IP |
| **OS-Level Printing** | `printing` (`5.15.x`) | Android `PrintManager` (Mopria / vendor Print Service plugins) | `UIPrintInteractionController` (AirPrint) | Windows Print Spooler (`winspool.drv` / PDF rasterization) |
| **Direct Dye-Sub Printer SDKs** | None natively | HiTi Android SDK (on request), Citizen SDK, or USB Bulk / IPP print server bridge | AirPrint or vendor iOS SDKs (e.g., HiTi iOS SDK); DNP typically requires print server / WCM-style bridge | Native Windows drivers for DNP DS620/DS-RX1HS, Citizen CY-02, HiTi P525L + vendor status DLLs |
| **Local HTTP + QR Sharing** | `shelf` + `qr_flutter` | Native network discovery / Wi-Fi IP lookup | Bonjour/Local Network permission in `Info.plist` | Windows Firewall prompt on first LAN bind |
| **Secondary Display Slideshow** | Window/route state | `DisplayManager` + `Presentation` API | `UIScreen` / `UIWindowScene` external display | Multi-window / secondary monitor fullscreen |
| **Image Processing (300 DPI)** | `image` in Dart Isolates | Bitmap/RenderEffect/OpenGL/Vulkan if needed | CoreImage / Metal if needed | C++ SIMD/Direct2D if needed |

---

## 2. Camera Integration Feasibility

### 2.1 Category A: Built-in Cameras (Version 1 Priority)
- **Android (Phase 1):** Primary V1 target. Supported via Flutter `camera` (CameraX/Camera2). Native Kotlin extensions will handle:
  - Deterministic orientation & front-camera mirror-flip flags (preview mirrored for guest comfort, captured output un-mirrored or configurable).
  - Exposure/AE-lock stabilization between multi-shot bursts so booth lighting stays consistent.
  - Reliable hardware disconnect/lifecycle recovery when tablets sleep or wake.
- **iOS / iPadOS (Phase 2):** Supported via AVFoundation (`camera` + Swift extensions for flash/torch/focus lock). Requires `NSCameraUsageDescription` and `NSMicrophoneUsageDescription` in `Info.plist`.
- **Windows (Phase 3):** Built-in webcams work for basic previews, but commercial Windows booths primarily use external DSLRs or high-resolution UVC capture cards.

### 2.2 Category B: External DSLR & Mirrorless Cameras
**Architectural Rule:** `CaptureEngine` communicates solely with `CameraDriver`. Manufacturer implementations are isolated plugins.

#### Canon
- **Windows (Phase 3):** Official **Canon EDSDK (`EDSDK.dll`)** wrapped via C++ / Dart FFI provides live view stream, shutter trigger, ISO/aperture/shutter control, and immediate RAM/disk image transfer. Requires Canon developer registration & SDK redistribution license review.
- **Android / iOS:** Canon does **not** ship an official EDSDK for Android or iOS.
  - *Android path:* USB Host OTG (`UsbManager`) with custom PTP (`0x06` Still Image Class) or Wi-Fi **Canon CCAPI** on supported newer bodies.
  - *iOS path:* Wi-Fi CCAPI / PTP-IP only; wired USB DSLR control is severely constrained without MFi-certified hardware bridges.

#### Sony
- **Windows (Phase 3):** Official **Sony Camera Remote SDK** (C++) supports live view, settings, and remote capture over USB/Ethernet/Wi-Fi on compatible Alpha/Cinema cameras. Ideal via C++ Flutter Windows plugin or Dart FFI.
- **Android / iOS:** Official Sony Camera Remote SDK targets Windows/macOS/Linux (not mobile). Mobile control requires legacy Wi-Fi Camera Remote API (older models) or PTP/IP reverse-compatible subsets—must be documented per tested camera model, never broadly promised.

#### Nikon
- **Windows (Phase 3):** Official Nikon SDK (`TypeXXXX.md3` module DLLs per camera body family). Note that Nikon splits modules by body series, increasing maintenance surface.
- **Android / iOS:** No official public mobile SDK; limited to USB Host PTP on Android or Wi-Fi PTP/IP where supported.

---

## 3. Printing Hardware Feasibility & Honest Status Reporting

### 3.1 Target Commercial Photo Booth Printers
1. **DNP DS620 / DS-RX1HS:** Industry standard 4×6" and 2×6" cut dye-sub printers (~8–12s per print).
   - *Windows:* Full native Windows printer drivers + DNP Hot Folder / status monitoring tools.
   - *Android/iOS:* No universal native driver built into stock Android/iOS. Requires either: (a) Android Print Service plugin / CUPS/IPP print server bridge (e.g., WCM-style wireless print module or local companion host), or (b) verified USB bulk-transfer driver integration.
2. **HiTi P525L:** Popular for mobile/portable booths; HiTi provides developer SDKs (by vendor approval) for Windows, Android, and iOS. Strong candidate for our **first verified direct-SDK printer adapter** on Android once SDK agreement/hardware is on-hand.
3. **Citizen CY-02:** High-capacity dye-sub printer; strong Windows driver + Citizen SDK ecosystem (Windows/Android).

### 3.2 Critical Printing Limitations & Engineering Mitigations
- **Spooler vs. Physical Completion:** Standard OS print APIs (`printing` / Android `PrintManager` / Windows Spooler) often report success once bytes are handed to the OS queue, **not** when ink/ribbon finishes transferring onto paper.
  - *Mitigation:* `HardwarePrintStatus` explicitly models `handedToSpooler` separately from `confirmedPrintedByHardware`. The UI and queue logs report this distinction honestly.
- **Paper/Ribbon Out & Jams:** Only vendor SDKs/status ports expose media-remaining counters and ribbon-end errors. The `PrinterAdapter` exposes an optional `PrinterTelemetry` capability flag so the UI shows live media counts only when backed by real hardware telemetry.
- **2×6" Strip Cutting:** Many dye-sub printers natively print `4×6"` and use a hardware 2-inch cutter (`2-up` split) rather than feeding 2×6" paper. Template/Print composition must support optional `2-up` side-by-side `1200×1800` output when targeting hardware cutters.

---

## 4. Environment & Hardware Risks Identified During Initialization

| Risk | Severity | Details & Mitigation |
| :--- | :--- | :--- |
| **Missing Flutter SDK on Dev Host** | **High (Current Blocker for Build/Test)** | Inspection found Git and Android SDK (`platforms` 34 & 35, NDK, Java 22), but no Flutter/Dart SDK, no Android Studio, no AVDs, and no Visual Studio C++ toolchain. Must install Flutter SDK to execute `flutter analyze`, `flutter test`, and `flutter build`. |
| **JDK 22 vs. Android Gradle Plugin** | **Medium** | Host default Java is JDK 22. Some Android Gradle Plugin / Gradle combinations require JDK 17 or 21. Verify `gradle.properties` / `JAVA_HOME` during first Android build. |
| **Printer & DSLR Hardware Access** | **High** | Real printer/DSLR integrations cannot be verified on emulators. Must obtain physical test units (e.g., HiTi P525L or DNP DS620 + Canon/Sony test body) before certifying any hardware adapter as production-ready. |
| **Android Scoped Storage & USB Permissions** | **Medium** | USB OTG permissions reset if device sleeps or cable flickers; Kotlin layer must handle `ACTION_USB_DEVICE_ATTACHED` / detached intents and wake-lock rules cleanly. |
| **Memory Pressure on 300 DPI Images** | **Medium** | Multiple `1200×1800` or `4000×6000` RGBA buffers can cause OOM on 3–4 GB Android tablets. Use downscaled preview buffers for UI and sequential isolate processing for full-res output. |

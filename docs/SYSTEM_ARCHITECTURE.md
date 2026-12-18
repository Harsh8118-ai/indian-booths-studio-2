# System Architecture — Indian Booths Studio

**Document Status:** Draft v1.0 (Assignment 1)  
**Architectural Style:** Offline-First Modular Clean Architecture (Feature-First + Domain Boundaries)

---

## 1. Architectural Overview

Indian Booths Studio separates user-facing presentation from business orchestration, domain contracts, local persistence, image processing, and platform-specific hardware drivers.

```text
+-----------------------------------------------------------------------+
|                         PRESENTATION LAYER                            |
|  Flutter Material 3 UI (Custom Ivory/Charcoal/Olive Design System)    |
|  - Guest Kiosk Flows (Welcome, Capture, Preview, Print, QR Share)     |
|  - Operator Dashboard (Overview, Events, Camera, Printer, Gallery)    |
|  - Riverpod Controllers / ViewModels (No business logic in Widgets)   |
+-----------------------------------+-----------------------------------+
                                    | depends on
                                    v
+-----------------------------------------------------------------------+
|                    APPLICATION / ORCHESTRATION LAYER                  |
|  - CaptureCoordinator (Session state machine, countdowns, retakes)    |
|  - CompositionPipeline (Isolate worker queue, non-destructive edits)  |
|  - PrintQueueManager (Idempotent job queue, approval & retry states)  |
|  - ShareServerManager (Local HTTP token lifecycle & QR issuance)      |
|  - SessionRecoveryService (Startup reconciliation & orphan cleanup)   |
+-----------------------------------+-----------------------------------+
                                    | uses contracts from
                                    v
+-----------------------------------------------------------------------+
|                             DOMAIN LAYER                              |
|  Pure Dart Entities, Value Objects, Failures, & Abstract Interfaces   |
|  - CameraDriver, CaptureSession, TemplateDefinition, ImageProcessor   |
|  - PrinterAdapter, PrintJob, EventWorkspace, ShareToken, AiProvider   |
+-------+---------------------------+---------------------------+-------+
        |                           |                           |
        v                           v                           v
+---------------+       +-----------------------+       +---------------+
|  DATA &       |       |  IMAGE PROCESSING     |       |  HARDWARE     |
|  STORAGE      |       |  ENGINE               |       |  INTEGRATION  |
|  - Drift/SQL  |       |  - Dart Isolates      |       |  - Built-in   |
|  - FileSystem |       |    (`image` pkg)      |       |    Mobile Cam |
|  - Backup/Log |       |  - Native Filters     |       |  - DSLR Bridge|
+---------------+       +-----------------------+       |  - Printer    |
                                                        |    Adapters   |
                                                        |  - Ext Screen |
                                                        +---------------+
```

### Key Dependency Rules
1. **UI Widgets never contain business logic** or direct SQL/file/hardware calls. Widgets watch Riverpod providers and emit user intents.
2. **Domain Layer has zero Flutter/OS dependencies** (pure Dart), allowing core rules, state machines, and layout math to be unit-tested fast on any host.
3. **Hardware engines sit behind abstract interfaces** (`CameraDriver`, `PrinterAdapter`, `ExternalDisplayDriver`). Business engines never import manufacturer SDKs or `package:camera` directly.
4. **AI Processing sits behind `AiTransformProvider`** as an optional post-capture stage, isolated from capture and printing so V1 works without AI.

---

## 2. Ten Independent Core Modules

### A. Camera Engine (`lib/hardware/camera/`)
- **Contract (`CameraDriver`):**
  - `discoverCameras()` -> `List<CameraDeviceInfo>`
  - `connect(CameraDeviceInfo device)` / `disconnect()`
  - `statusStream` -> `Stream<CameraConnectionState>` (`disconnected`, `connecting`, `ready`, `capturing`, `error`)
  - `previewStream` / `buildPreviewWidget()`
  - `capturePhoto(CaptureSettings settings)` -> `Future<RawCaptureResult>`
  - `startVideoRecording(...)` / `stopVideoRecording()`
  - `applySettings(CameraSettings)`
- **Implementations:**
  - `MobileCameraDriver` (Android CameraX / iOS AVFoundation via Flutter `camera` + native channel extensions where needed).
  - `DslrBridgeDriver` (Phase 3 / verified SDK implementations via C++ FFI on Windows or PTP/Wi-Fi bridges on mobile).
  - `NoOpCameraDriver` / `DiagnosticCameraDriver` (explicitly marked for hardware-absent UI testing, never disguised as production hardware).

### B. Capture Engine (`lib/features/capture/` + `lib/domain/capture/`)
- **Responsibilities:** Session lifecycle, countdown orchestration, N-shot capture sequence, video capture sequence, retake replacement, and persistent checkpointing.
- **State Machine:**
  `idle` -> `countdown` -> `capturing` -> `frameReview` -> (loop until `capturedCount == targetCount` or `retake`) -> `selectingFavorites` -> `editing` -> `composing` -> `awaitingPrint` -> `completed` (or `interrupted` / `failed`).
- Every captured frame is written atomically to disk and recorded in SQLite `captures` **before** the next countdown begins, ensuring crash recovery.

### C. Template Engine (`lib/features/templates/` + `lib/domain/templates/`)
- **Data Model (`TemplateDefinition`):**
  - `id`, `name`, `format` (`standard4x6`, `strip2x6`, `custom`)
  - `canvasWidthPx`, `canvasHeightPx`, `dpi` (default `300`)
  - `backgroundAssetPath`, `overlayAssetPath`
  - `photoSlots`: list of `PhotoSlotSpec` (`slotIndex`, normalized/pixel `x`, `y`, `width`, `height`, `rotationDeg`, `fitMode` (`cover`, `contain`), `cornerRadiusPx`)
  - `textSlots`: list of `TextSlotSpec` (event title, date, font, color, alignment)
- **Composition Rules:**
  - Pure math helper computes source crop rect preserving aspect ratio (no stretching).
  - Rendering runs in a dedicated `Isolate` (background worker) producing a 300 DPI PNG/JPEG print file plus a downscaled screen preview JPEG.

### D. Image Processing Engine (`lib/features/processing/`)
- **Pipeline:** `Original File (Immutable)` -> `EditRecipe (JSON parameters)` -> `Edited Frame` -> `Template Composition`.
- **Operations (V1):** Brightness, Contrast, Saturation, LUT/Color matrix filters (B&W, Warm Vintage, Crisp Studio), lightweight bilateral/blur-blend skin smoothing, digital prop PNG overlay placement.
- **Future Hooks (Disabled V1):** `BackgroundRemovalEngine` (interface for MLKit/Vision/ONNX) and `AiTransformProvider`.

### E. Printing Engine (`lib/features/printing/` + `lib/hardware/printing/`)
- **Contract (`PrinterAdapter`):**
  - `discoverPrinters()`, `connect()`, `disconnect()`
  - `connectionStateStream`
  - `queryCapabilities()` (supported paper sizes, telemetry support flag)
  - `submitPrintJob(PrintPayload payload)` -> `Future<PrintDispatchResult>`
  - `queryJobStatus(String externalJobId)` -> `Future<HardwarePrintStatus?>` (nullable when driver only supports spooler handoff)
- **Queue & Idempotency:**
  - Every print request generates a UUID `jobId` + deterministic `idempotencyKey`.
  - Job transitions are persisted in SQLite *before* invoking the native printer adapter.
  - On app restart, jobs stuck in `printing` are flagged `needs_verification` rather than blindly re-sent, preventing duplicate physical prints.
  - Approval modes: `guest_auto` (guest clicks Print -> `pending`) vs `operator_approval` (guest requests Print -> `awaiting_approval`).

### F. Event Management (`lib/features/events/`)
- Enforces hard isolation: `ActiveEventScope` provides the `eventId` and resolved workspace root `<app_support>/indian_booths_studio/events/<eventId>/`.
- Repositories always require `eventId` as an explicit parameter; no global unscoped media queries exist.

### G. Sharing Engine (`lib/features/sharing/`)
- Embedded local HTTP server (`shelf`) bound to local LAN interface on an ephemeral or configured port.
- Endpoints:
  - `GET /d/<token>` — validates signed/stored `ShareToken` (checks event active state, expiry timestamp, download limit, and canonicalized path within event directory). Serves file with `Content-Disposition: attachment`.
  - Rejects path traversal, expired tokens, and requests outside the active event scope (`403`/`404`).
- QR code generated locally via `qr_flutter` pointing to `http://<local-ip>:<port>/d/<token>`.

### H. Slideshow Engine (`lib/features/slideshow/`)
- Subscribes to `EventGalleryStream` for newly approved compositions in the active event.
- Supports in-app full-screen presentation and secondary-display presentation via platform `ExternalDisplayDriver`.
- Pre-decodes next slide at display resolution (never raw 300 DPI print buffer) to keep memory footprint bounded.

### I. Admin Module (`lib/features/operator/` & `lib/features/settings/`)
- Protected by local PIN verification (hashed with per-install salt via SHA-256 + `flutter_secure_storage` / salted local hash).
- Houses Event Selection/Creation, Overview KPIs, Camera Diagnostics, Printer Queue & Reprints, Template Manager, Event Gallery/Export, Storage Monitor, and App Settings.

### J. Storage Engine (`lib/core/storage/` & `lib/data/database/`)
- **SQLite (`drift`)** for all structured state, WAL mode enabled, run on background isolate (`NativeDatabase.createInBackground`).
- **File System (`StorageManager`):**
  ```text
  <AppSupportDir>/indian_booths_studio/
  ├── db/
  │   └── studio.sqlite
  ├── logs/
  │   └── studio_YYYY-MM-DD.log
  ├── templates/
  │   └── builtin/ & custom_global/
  └── events/
      └── <event_uuid>/
          ├── templates/
          ├── sessions/
          │   └── <session_uuid>/
          │       ├── originals/
          │       ├── edited/
          │       ├── compositions/
          │       ├── previews/
          │       └── videos/
          └── exports/
  ```
- Atomic write pattern: write to `.tmp` -> flush -> rename to final path -> verify size > 0 -> commit SQLite row.

---

## 3. State Management & Routing Architecture

- **State Management:** `flutter_riverpod` (`^3.5.0`) using explicit `Notifier` / `AsyncNotifier` classes per feature, with dependency overrides for platform hardware adapters and tests.
- **Routing:** `go_router` (`^18.2.1`) with declarative route guards:
  - `/splash` -> initialization, DB migration, storage check, session recovery check
  - `/welcome` -> mode entry / active event entry
  - `/operator/login` -> local PIN authentication
  - `/operator/dashboard` -> shell navigation (Overview, Events, Camera, Printer, Templates, Gallery, Settings)
  - `/operator/events` -> Event Selection & Creation
  - `/operator/settings` -> Application, Guest, Print, Storage & Slideshow settings
  - `/guest/...` -> Full-screen kiosk routes (future phase, locked behind active event validation)

---

## 4. Concurrency & Performance Model

1. **Main UI Isolate:** Renders 60 FPS animations, countdowns, and dashboard state only.
2. **Database Isolate:** Drift background isolate handles all SQLite reads/writes asynchronously.
3. **Image Worker Isolate Pool:** Bounded worker (`Isolate.run` / long-lived worker isolate) handles JPEG/PNG decoding, EXIF orientation normalization, filters, crop/resize, and 300 DPI template composition.
4. **Native Threads:** Camera preview frames and printer spooling execute on OS-native threads via Platform Channels (Kotlin/Swift) or FFI (Windows C++), delivering handles/file paths back to Dart rather than copying large raw byte buffers across the bridge unnecessarily.

---

## 5. Future AI Architecture Boundary

```text
[Capture Engine] ---> [Original Capture]
                             |
         +-------------------+-------------------+
         | (Standard V1 Path)                    | (Future V2+ AI Path - Disabled in V1)
         v                                       v
[Image Processing Engine]             [AiTransformOrchestrator]
         |                                       |--> AiTransformProvider (Interface)
         |                                       |     - RemoteApiAiProvider (online)
         |                                       |     - LocalModelAiProvider (future)
         |                                       v
         +-----------------> [Template Composition Engine] <---+
                                        |
                                        v
                          [Printing & Sharing Engines]
```

In V1, `AiFeatureFlag.enabled == false`, and `AiTransformProvider` has no active network implementation, ensuring zero external dependencies or accidental online calls during offline booth operation.

# Product Requirements Document (PRD) — Indian Booths Studio

**Document Status:** Draft v1.0 (Assignment 1 — Project Initialization & Architecture)  
**Product Name:** Indian Booths Studio  
**Brand Owner:** Indian Booths  
**Target Platforms:** Phase 1: Android (Phones & Tablets) | Phase 2: iOS (iPhone & iPad) | Phase 3: Windows Desktop  

---

## 1. Executive Summary & Product Vision

**Indian Booths Studio** is a commercial, offline-first, modular photo booth software platform engineered for live event operations (weddings, corporate activations, parties, exhibitions, and brand experiences).

The platform is designed as an original, reliable, commercially viable alternative to established photo booth suites (such as dslrBooth, LumaBooth, Touchpix, Snappic, and Breeze) without copying proprietary implementations.

### Core Product Pillars
1. **Commercial Reliability First:** Zero-freeze UI, crash/session recovery, non-destructive image handling, idempotent print queues, and structured error logging.
2. **Strict Offline-First Operation:** Every core booth workflow—capture, processing, template rendering, printing, slideshow, event management, and local QR sharing—must function with zero internet connectivity.
3. **Dual-Mode Experience:** Clean separation between a dense, capable **Operator Mode** and a distraction-free, kiosk-grade **Guest Mode**.
4. **Universal Experience Architecture:** Built to support multiple booth formats (Standard, Strip, Mirror Selfie, Magazine, Vintage, DSLR, and future AI Booths) over a shared core.

---

## 2. Target Users & Operating Modes

### 2.1 Operator Mode
Used by event technicians, booth attendants, and studio owners to configure and supervise live events.

**Capabilities:**
- Create, switch, edit, and archive isolated **Events**.
- Select experience types and configure capture parameters (photo count, countdown durations, retake rules, video duration).
- Manage built-in and custom uploaded templates (PNG/JPG overlays & backgrounds, photo slot mapping).
- Configure print formats (`4×6` Standard, `2×6` Strip), copy quantities, and approval mode (Guest vs. Operator approval).
- Inspect and configure connected camera hardware and live preview.
- Configure printer adapter, monitor live print queue, inspect failed/completed jobs, and trigger safe reprints.
- Browse event galleries (originals, edited shots, final compositions, videos) and session history.
- View live event statistics (sessions, captures, videos, prints, storage utilization).
- Manage application settings, operator access PIN/lock, storage policies, and slideshow configuration.

### 2.2 Guest Mode
Used by event attendees with zero technical instruction required.

**Kiosk Principles:**
- Full-screen, distraction-free, high-contrast touch interface with large hit targets.
- Administrative controls, OS navigation chrome, and other events' data must **never** be exposed in Guest Mode.
- Exit from Guest Mode to Operator Mode requires explicit operator authentication (local PIN / gesture + PIN).

**Standard Guest Journey:**
1. **Welcome Screen** (event branding + experience selection if enabled).
2. **Start Experience** (tap to begin session; creates recoverable session record).
3. **Automatic Countdown & Multi-Photo Capture** (configurable sequence, e.g., 3 or 4 photos, with live preview & visual/audio countdown cues).
4. **Preview & Retake** (review captured frames; retake individual or full sequence if permitted).
5. **Select Favourite Photographs & Optional Edits** (filters, brightness/contrast/saturation, skin smoothing, digital props where enabled).
6. **Generate Final Composition** (background isolate composition onto event template at 300 DPI).
7. **Print Approval** (immediate guest approval or queued for operator approval).
8. **Print Dispatch** (clear status feedback without blocking next session).
9. **Digital Delivery via Local QR Code** (and platform-native local sharing where supported).

---

## 3. Experience Catalog & Scope Boundaries

| Experience Type | V1 Scope | Notes |
| :--- | :--- | :--- |
| Standard Photo Booth (`4×6` / multi-shot) | **In Scope (V1)** | Built-in mobile camera primary; configurable photo count |
| Strip Photo Booth (`2×6` vertical strip) | **In Scope (V1)** | 3-shot / 4-shot / N-shot configurable layout |
| Magazine Photo Booth | **V1 Template-Driven** | Implemented via custom overlay templates (`4×6` print format) |
| Vintage Photo Booth | **V1 Template + Filter** | Monochrome/sepia filter presets + vintage frame templates |
| Mirror Selfie Booth | **Architecture Ready** | Uses vertical kiosk layout + touch-to-start animations (phase-in UI profile) |
| DSLR Photo Booth | **Phase 1 Architecture / Phase 3 Full SDK** | Abstraction layer in V1; verified manufacturer SDKs prioritized on Windows/supported bridges |
| AI Photo Booth | **Explicitly Disabled in V1** | Separate `AiTransformProvider` contract only; no generative AI in V1 |

---

## 4. Functional Requirements by Module

### 4.1 Camera Engine (`A`)
- Abstract camera interface (`CameraDriver`) decoupling capture logic from hardware vendor/OS.
- Built-in front/rear camera discovery and switching (Android in Phase 1; iOS/iPadOS in Phase 2).
- Real-time live preview stream, connection health monitoring, explicit error reporting, and graceful disconnect recovery.
- Extensible registration for future external DSLR/mirrorless adapters (Canon, Nikon, Sony) without rewriting Capture Engine.

### 4.2 Capture Engine (`B`)
- Session state machine supporting configurable shot counts (`N >= 1`, e.g., 3-photo, 4-photo, custom).
- Configurable countdown timer per shot and inter-shot interval.
- Support for retake workflows (per-frame retake or full-session restart, policy-controlled by operator).
- Separate Video Capture workflow with configurable max recording duration and playback preview.
- Persistent session checkpointing after every captured asset for crash/interruption recovery.

### 4.3 Template Engine (`C`)
- Reusable, JSON-serializable `TemplateDefinition` data model (never hardcoded into UI screens).
- Support PNG (with alpha transparency) and JPG assets for backgrounds and foreground overlays.
- Explicit canvas dimensions, photo slot coordinates (`x, y, width, height, rotation, fitMode`), and text slot metadata.
- Aspect-ratio-preserving placement (`cover` center-crop / focal-point crop — never stretch or distort).
- Built-in starter templates + custom operator template upload & validation.
- V1 Print Output Standards:
  - **Standard Photo:** `4 × 6` inches @ `300 DPI` = `1200 × 1800 px` (or `1800 × 1200 px` landscape).
  - **Photo Strip:** `2 × 6` inches @ `300 DPI` = `600 × 1800 px` (and optional `4 × 6` double-strip `2-up` cut layout for dye-sub printers).

### 4.4 Image Processing Engine (`D`)
- Completely decoupled from Camera Engine; executes in background isolates or native workers to prevent UI freezes.
- Strictly **non-destructive pipeline**: retains `original`, `edited`, and `final_composition` files separately.
- V1 Capabilities: Brightness, Contrast, Saturation, curated color/monochrome filters, lightweight skin smoothing, digital prop compositing.
- Architecture hooks (disabled/unimplemented in V1): Background removal (`BackgroundSegmenter`) and AI transformation (`AiTransformProvider`).

### 4.5 Printing Engine (`E`)
- Clean `PrinterAdapter` abstraction supporting one active printer per booth in V1.
- Print-ready RGB/PDF raster generation matching exact DPI/bleed requirements.
- Configurable print quantity per session and per template.
- Dual approval modes: **Guest Approval** (auto-enqueue on guest confirm) and **Operator Approval** (enqueue in `awaiting_approval` until operator approves).
- Persistent print queue with unique Job IDs and explicit states: `pending`, `awaiting_approval`, `processing`, `printing`, `completed`, `failed`, `cancelled`.
- Idempotent retry mechanism preventing duplicate physical prints when retrying failed jobs.
- Honest status reporting: clearly distinguish OS spooler handoff from true hardware print confirmation where vendor APIs do not expose completion telemetry.

### 4.6 Event Management (`F`)
- Hard workspace isolation per event (dedicated DB scope + isolated directory tree `<storage_root>/events/<event_id>/`).
- Event metadata (name, date, type, status), event-specific capture/print/slideshow settings, assigned templates, sessions, media, sharing records, and aggregated statistics.
- Instant operator switching between events with zero cross-event data leakage.

### 4.7 Sharing Engine (`G`)
- Local HTTP file-delivery server (`shelf`) serving approved event outputs over local Wi-Fi / hotspot.
- Cryptographically random, time-bounded, event-scoped download tokens embedded in local QR codes (`qr_flutter`).
- Support for platform-native local sharing alternatives (Android Sharesheet / Nearby / Wi-Fi Direct guidance; AirDrop on iOS in Phase 2).
- No cloud dependency required for guest photo download.

### 4.8 Slideshow Engine (`H`)
- Live event slideshow displaying approved compositions/captures.
- Full-screen mode with configurable slide interval, transition style, and event branding overlay.
- External display output support where OS APIs expose secondary screens.
- Runs asynchronously without contending with active capture or printing threads.

### 4.9 Admin Module (`I`)
- PIN-protected Operator Dashboard providing live overview metrics, camera diagnostics, printer queue controls, template management, event gallery/export, and application/storage settings.

### 4.10 Storage Engine (`J`)
- SQLite structured metadata store + file-system media store (no large binaries inside SQLite).
- Atomic file writes, checksum/existence verification, available disk space monitoring with low-storage warnings, session recovery reconciliation on startup, and export/backup architecture.

---

## 5. Non-Functional Requirements

| Category | Requirement |
| :--- | :--- |
| **Offline Capability** | 100% of core event capture, rendering, printing, slideshow, and local QR sharing works without internet. |
| **Responsiveness** | UI remains at 60 FPS during countdowns and navigation; heavy image composition runs off the main isolate. |
| **Crash Recovery** | App restart restores active event context, resumes pending print jobs safely (without duplicate prints), and flags interrupted sessions for operator review/recovery. |
| **Data Integrity** | Originals are immutable once written; SQLite runs in WAL mode with foreign keys enforced. |
| **Security** | Operator PIN required to leave Guest Mode or edit settings; local download URLs validate event scope, token signature/nonce, and expiration; path traversal strictly blocked. |
| **Observability** | Structured local rotating logs (`info`, `warn`, `error`, `hardware`) accessible in Operator diagnostics; errors are never silently swallowed. |
| **UI/UX Aesthetic** | Light luxury palette (Ivory `#FAF8F5`, Charcoal `#1C1C1A`, Warm Grey `#EBE7E0`, Muted Olive `#5C6B50`), refined typography, large touch targets (`>= 48dp`), minimal purposeful motion. |

---

## 6. Version 1 Out-of-Scope & Explicit Non-Claims

1. **Generative AI Transformations:** Architecture interfaces prepared; feature disabled in V1.
2. **Drag-and-Drop Visual Template Editor:** V1 uses structured slot configuration + PNG/JPG asset upload; full visual canvas editor deferred post-V1.
3. **Universal Plug-and-Play DSLR Support on Mobile:** Only verified native/protocol integrations are shipped; no false compatibility claims.
4. **Cloud Sync / SMS / Email Gateways:** Deferred until offline core is field-proven; online features will be strictly additive.

# Technical Decisions & Architecture Decision Records (ADRs)

**Document Status:** Draft v1.0 (Assignment 1)

---

## ADR-001: Cross-Platform Framework & Native Boundary
- **Decision:** Use **Flutter + Dart** for shared UI, state management, domain logic, SQLite persistence, template layout math, and local HTTP sharing, while isolating camera, DSLR, external display, and dye-sub printer hardware behind abstract Dart interfaces backed by **Kotlin (Android)**, **Swift (iOS)**, and **C++/Dart FFI (Windows)**.
- **Rationale:** Matches the 3-phase target (Android -> iOS -> Windows) with one maintainable codebase while respecting OS/SDK hardware differences instead of forcing fragile cross-platform hacks.

## ADR-002: State Management & Dependency Injection
- **Decision:** Use **`flutter_riverpod` (`^3.5.0`, MIT)** as the single consistent state-management and dependency-injection mechanism.
- **Alternatives Considered:** `flutter_bloc` (more boilerplate for reactive hardware streams + DI pairing), `provider` (older, lacks compile-safe family/async primitives and clean test overrides).
- **Benefits:** Built-in `AsyncNotifier`/`Notifier`, clean stream watching for camera/printer status, trivial `ProviderScope` overrides for unit/widget testing without mock-leaking into production code.

## ADR-003: Navigation & Mode Isolation
- **Decision:** Use **`go_router` (`^18.2.1`, BSD-3-Clause)** with explicit route trees for `/splash`, `/welcome`, `/operator/*`, and future `/guest/*`.
- **Rationale:** Declarative deep linking, redirect guards for PIN-protected Operator routes and active-event checks, and clean nested shell navigation for the tablet/desktop Operator Dashboard.

## ADR-004: Local Relational Database
- **Decision:** Use **SQLite via `drift` (`^2.36.0`, MIT)** + `sqlite3` (avoiding deprecated `sqlite3_flutter_libs` stub where modern `sqlite3` native assets apply, or verifying exact Android/Windows resolution during build).
- **Alternatives Considered:** `sqflite` (raw string SQL, weak migration verification, no compile-time query typing, Windows desktop requires separate `sqflite_common_ffi`).
- **Benefits:** Single API across Android, iOS, and Windows; background isolate support (`NativeDatabase.createInBackground`) prevents UI jank; typed schema migrations.

## ADR-005: Image Processing & 300 DPI Composition
- **Decision:** Use **`image` (`^4.13.0`, MIT)** inside dedicated Dart background isolates for V1 template composition (`1200×1800` and `600×1800`) and non-destructive adjustments, with an interface boundary allowing native Kotlin/Swift/C++ acceleration if profiling shows bottlenecks on high-megapixel frames.
- **Known Limitation:** Pure Dart pixel manipulation is slower than GPU shaders on 24MP+ DSLR files; downscaling to print-target dimensions (`<= 1800px` edge) before filter passes keeps V1 fast while preserving 300 DPI print sharpness.

## ADR-006: Offline Local QR Sharing
- **Decision:** Embed a local HTTP server using **`shelf` (`^1.4.3`, BSD-3-Clause)** paired with **`qr_flutter` (`^4.1.0`, BSD-3-Clause)**.
- **Security Rules:** Cryptographic 128-bit tokens stored in `sharing_records`, strict event-scope validation, expiration timestamps (`expires_at`), canonical path verification (zero path traversal), and LAN-only download links.

## ADR-007: Printing Abstraction & Idempotency
- **Decision:** Implement an abstract `PrinterAdapter` paired with a persistent `PrintQueueManager`, using **`printing` (`^5.15.1`, Apache-2.0)** as the baseline OS print spooler adapter in V1 and adding vendor-specific adapters (HiTi, DNP, Citizen) behind the same interface.
- **Known Limitation:** `printing` delegates to Android `PrintManager` / iOS AirPrint / Windows Spooler, which may not report physical ribbon/paper errors or exact completion. The `PrintJob` model explicitly surfaces `statusDetail` rather than fabricating hardware confirmation.

## ADR-008: Retention of `package:material_ui` (Assignment 2 Architecture Review)
- **Decision:** Retain `material_ui: ^1.1.0` (resolved `1.14.0`) and `package:material_ui/material_ui.dart` imports rather than migrating back to `package:flutter/material.dart`.
- **Technical Finding:** Inspection of the installed Flutter `3.50.3` SDK (`packages/flutter/lib/material.dart`) confirmed that `package:flutter/material.dart` is formally `@Deprecated('Use package:material_ui/material_ui.dart instead. This feature was deprecated after v3.47.0-0.0.pre.')`. Flutter `3.50.3`'s `flutter create` intentionally adds `material_ui` as a direct dependency.
- **Risks of Removing `material_ui`:** Migrating back to `package:flutter/material.dart` re-introduces 18+ `deprecated_member_use` analyzer diagnostics and risks breaking compilation in future Flutter releases where the legacy `flutter/material.dart` barrel is removed. Retaining `material_ui` keeps `flutter analyze` at zero issues while preserving Material Design 3 styling.

## ADR-009: Operator PIN Key Derivation & Secure Credential Storage (Assignment 2)
- **Decision:** Replace Assignment 1's 1000-round iterative SHA-256 with **Argon2id** (`cryptography: ^2.9.0`, Apache-2.0) and persist encoded hashes exclusively inside platform keystores via **`flutter_secure_storage: ^9.2.4`** (BSD-3-Clause; Android EncryptedSharedPreferences/Keystore, iOS Keychain, Windows DPAPI), paired with 5-attempt failed-PIN cooldown protection.
- **Security Rationale:** 4–6 digit numeric PINs have a small keyspace ($10^6$ max), making fast hashes vulnerable to offline GPU brute-force. Memory-hard Argon2id (`16 MiB`, `iterations: 2`, `parallelism: 1`) raises offline cracking cost significantly while remaining responsive (~100–250ms) on booth hardware.

---

## Package Verification Summary (Verified Prior to Adoption)

| Package | Verified Version | License | Platforms | Maintenance & Limitations |
| :--- | :--- | :--- | :--- | :--- |
| `flutter_riverpod` | `3.5.0` | MIT | All | Actively maintained; standard Riverpod 3 APIs |
| `go_router` | `18.2.1` | BSD-3-Clause | All | Official Flutter team package; requires careful guard testing |
| `drift` | `2.36.0` | MIT | Android, iOS, Windows | Actively maintained; requires `build_runner` + `drift_dev` in dev_dependencies |
| `camera` | `0.12.1` | BSD-3-Clause | Android, iOS, Windows | Official Flutter plugin; Windows camera capabilities vary by WinRT drivers; fails on emulators without passthrough |
| `image` | `4.13.0` | MIT | Pure Dart (All) | Actively maintained; CPU-bound — must run in `Isolate` |
| `printing` | `5.15.1` | Apache-2.0 | Android, iOS, Windows | Actively maintained; OOM risk on mobile if oversized PDFs aren't sized to 300 DPI |
| `qr_flutter` | `4.1.0` | BSD-3-Clause | Pure Dart/Flutter | Lightweight local QR widget rendering |
| `shelf` | `1.4.3` | BSD-3-Clause | Dart VM (Android, iOS, Windows) | Official Dart team HTTP server; requires local IP resolution & firewall/Local Network permissions |
| `uuid` | `4.x` | MIT | Pure Dart | Zero native dependencies |

*(Note: For Assignment 1's shell foundation, only lightweight core packages actually used by the initial screens—such as `flutter_riverpod`, `go_router`, and `intl` if needed—should be added now, keeping `pubspec.yaml` minimal until each module is implemented.)*

---

## Environment Inspection Findings (2026-12-18)

- **Workspace:** `H:\Abhiyanta\Photo Booth India\indian-booths-studio` (initially empty, no `.git` repository yet).
- **Git:** `2.46.0.windows.1` installed.
- **Android SDK:** Present at `C:\Users\tyagi\AppData\Local\Android\Sdk` (`platforms`: `android-34`, `android-35`; `build-tools`: `34.0.0`, `35.0.0`; `cmdline-tools`: `19.0-alpha01`; `ndk`: `25.1`, `27.0`, `27.1`, `28.0`; `adb` active).
- **Java:** JDK `22` (`22+36-2370`).
- **Missing / Unavailable on Host:**
  - **Flutter & Dart SDK:** Not installed / not on PATH.
  - **Android Studio / AVDs:** Not installed; 0 emulators configured; 0 physical devices attached.
  - **Visual Studio (C++ Windows Build Tools):** Not installed (required later for Phase 3 Windows builds).
  - **Xcode:** Not applicable (Windows host).

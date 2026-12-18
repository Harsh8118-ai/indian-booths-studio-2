# Development Roadmap — Indian Booths Studio

**Document Status:** Draft v1.0 (Assignment 1)

---

## Phase 0: Project Initialization & Architecture (Current Assignment)
**Objective:** Establish engineering foundations, documentation, modular project skeleton, design system, and navigable application shell without fake hardware logic.

- [x] **Task 1:** Environment audit (Git, Android SDK, Java, missing Flutter/VS toolchains documented).
- [x] **Task 2:** Technical feasibility & package verification.
- [x] **Task 3:** Architecture, PRD, Database, Hardware, Roadmap, and ADR documentation (`docs/`).
- [ ] **Task 4:** Modular Flutter project initialization (`core`, `domain`, `data`, `features`, `hardware`, `shared`).
- [ ] **Task 5:** Premium Ivory/Charcoal/Olive Material 3 design system & shared UI components.
- [ ] **Task 6:** Initial 6 shell screens (Splash, Welcome, Operator Login, Operator Dashboard, Event Selection, Settings) with realistic navigation.
- [ ] **Task 7:** `flutter analyze`, unit tests, widget navigation tests, and build verification (requires Flutter SDK installed on host).

---

## Phase 1A: Android Core Booth MVP (Offline Capture & Templates)
**Goal:** End-to-end offline photo capture, template composition, SQLite persistence, and local QR sharing using built-in Android camera.

- **Storage & Database:** Implement Drift SQLite schema (`events`, `event_settings`, `sessions`, `captures`, `templates`, `template_assets`, `application_settings`), migrations, workspace isolation, and startup crash recovery.
- **Event Management:** Full Create/Edit/Switch/Archive Event workflows with strict directory & query scoping.
- **Camera Engine (Android):** [In progress] `MobileCameraDriver` using Flutter's endorsed CameraX plugin for built-in front/rear discovery, preview, capture, permission handling, and lifecycle reconnect. DSLR devices are filtered out and deferred to Phase 3.
- **Capture Engine:** [In progress] Configurable N-shot countdown, retake workflow, per-event/session original-photo storage, SHA-256 integrity metadata, and SQLite session/capture records. Video capture remains deferred.
- **Template Engine:** `TemplateDefinition` parser, built-in `4×6` (`1200×1800`) and `2×6` (`600×1800`) templates, custom PNG/JPG upload, aspect-ratio-safe isolate compositor.
- **Sharing Engine:** Embedded `shelf` local HTTP server + expiring `ShareToken` issuance + `qr_flutter` guest QR modal + Android native share fallback.
- **Exit Gate:** Pending physical-device validation: 100 consecutive offline multi-shot sessions on a target Android tablet without crash, memory leak, or lost original image.

---

## Phase 1B: Image Processing, Verified Printing & Live Slideshow (Android)
**Goal:** Commercial event-ready processing, durable print queue, first verified printer adapter, and live slideshow.

- **Image Processing Engine:** Non-destructive `EditRecipe` pipeline (brightness, contrast, saturation, curated filters, lightweight skin smoothing, digital props) running in background isolates.
- **Printing Engine:** Persistent `PrintQueueManager` (idempotency keys, Guest vs. Operator approval modes, reprint controls, error logging) + `OsSpoolerPrinterAdapter` (`printing` / Android `PrintManager`) + first verified vendor SDK adapter (target: HiTi P525L or IPP/DNP bridge pending hardware access).
- **Slideshow Engine:** Fullscreen live gallery rotation + Android `Presentation` secondary display support.
- **Operator Diagnostics:** Real-time storage monitor, structured log viewer, and session recovery center.
- **Exit Gate:** Zero duplicate prints across forced app kills mid-queue; verified 300 DPI print output on target physical printer.

---

## Phase 2: iOS & iPadOS Expansion
**Goal:** Bring full feature parity to iPhone and iPad booths.

- **iOS Native Layer (Swift):** AVFoundation camera tuning, `UIPrintInteractionController` (AirPrint) adapter, AirDrop sharing integration, `UIScreen` external display slideshow, Local Network / Bonjour permissions for local QR server.
- **iPadOS Optimization:** Adaptive split-pane Operator Dashboard and kiosk Guided Access documentation.
- **Prerequisite:** macOS build host with Xcode & Apple Developer signing certificates.

---

## Phase 3: Windows Desktop Pro (DSLR & Commercial Printers)
**Goal:** Studio-grade Windows desktop booth software competing directly in the pro DSLR booth market.

- **Windows Native Plugins (C++ / Dart FFI):**
  - `CanonEdsdkDriver` (live view + shutter + raw/JPEG transfer via `EDSDK.dll`).
  - `SonyCameraRemoteDriver` (via Sony Camera Remote SDK C++).
  - `NikonSdkDriver` (as hardware/SDK modules are certified).
- **Windows Printing:** Direct Windows Print Spooler + DNP DS620/DS-RX1HS & Citizen CY-02 native driver profiles + `2-up` strip cutting support.
- **Multi-Monitor:** Dedicated fullscreen slideshow window on secondary HDMI display.
- **Prerequisite:** Visual Studio 2022 C++ Desktop workload + manufacturer SDK developer agreements + physical DSLR & dye-sub printers.

---

## Phase 4: AI Photo Booth & Optional Cloud Services (Post-V1)
**Goal:** Enable pluggable AI themes and optional online delivery without compromising offline core.

- Implement `AiTransformProvider` (cloud API and/or local GPU inference node) behind feature flags.
- Add AI Theme selector to Guest Mode (Royal Mughal Court, Bollywood Poster, Magazine Cover, Anime, 3D Character, etc.).
- Optional cloud gallery sync / SMS / WhatsApp delivery queue (retries automatically when internet is available).


### Phase 1A implementation notes (2026-12-18)

- Added the official Flutter `camera` plugin and an Android-first `MobileCameraDriver`; built-in front/rear cameras are supported while external/DSLR cameras are excluded.
- Added the operator Capture Studio route with live preview, configurable countdown and shot count, retake-last, and offline event-isolated original image persistence.
- Session and capture metadata are written to the existing Drift tables. Original files are written through the atomic media storage service.
- Android camera permission is declared in the manifest. Camera resources are released and reconnected across app lifecycle transitions.
- Added a GitHub Actions workflow to generate Drift code, analyze, test, and build a debug APK. Hardware validation still requires a physical Android device; no device is connected to the development environment.


### Template Engine implementation notes (2026-12-18)

- Added built-in print-resolution layout generation for 4×6 and 2×6 formats with configurable one-to-eight photo slots.
- Added template geometry validation and a raster composition service with cover/contain fitting, crop, rotation, optional background/overlay assets, and JPEG output. Source originals remain unchanged.
- Added event-scoped Drift persistence and active-template selection in the Operator Dashboard. The selected layout is associated with new capture sessions.
- Completed capture-to-composition integration: when the configured shot count is reached, the app generates a print-ready composition, stores it in that session's isolated Final folder, and records its relative path in SQLite.
- Automated tests cover catalog geometry and composition output. Custom template asset upload/management, guest review/approval, sharing, and physical printer output remain subsequent work.
- Physical Android camera and print-quality validation remain required before commercial deployment.


### Guest Review, Gallery & Local QR Sharing implementation notes (2026-12-18)

- Replaced the placeholder Gallery tab with event-scoped session retrieval from SQLite, showing original frames, available final compositions, capture status, and session timestamps.
- Added operator review completion and slideshow approval controls backed by the existing session fields.
- Added a local HTTP share server bound to the booth's LAN interface. Share tokens are random, event/session scoped, persisted in `sharing_records`, expire according to event QR settings, support revocation, and count successful downloads.
- Added QR presentation for final compositions. Guest devices must be connected to the same local network as the booth; the server does not upload photos to a cloud service.
- Remaining validation: test LAN address selection and Android network behavior on a physical device; verify guest download from a second device and test expiry/revocation under real event Wi-Fi conditions.


### Printing Engine implementation notes (2026-12-18)

- Added a durable event-scoped print queue backed by the existing Drift `print_jobs` table, including duplicate-enqueue protection, guest/operator approval, cancellation, retry, and explicit reprint records.
- Added PDF generation at the configured 4×6 and 2×6 print dimensions and Android system print dialog integration.
- The Android OS print flow reports `needsVerification` after submission because the system print dialog does not expose reliable printer-side physical completion telemetry. This is not a vendor SDK integration and physical output remains unverified.
- Added operator queue history and controls, plus print actions from reviewed gallery sessions.
- CI surfaced compile/analyzer issues in the initial integration; fixes have been pushed and a fresh full CI run is required before marking the phase verified.

### Live Slideshow implementation notes (2026-12-18)

- Added a protected fullscreen slideshow route with immersive display mode, black presentation background, animated transitions, configurable event rotation interval, manual previous/next controls, pause/resume, and exit.
- Slideshow content is loaded only from the active event's sessions explicitly approved for slideshow. Missing files are skipped without blocking the remaining gallery.
- Added an operator launch control in the event gallery. Launch is disabled when the event's slideshow setting is disabled.
- Android secondary-display / native Presentation support remains a later hardware-specific enhancement; current implementation presents fullscreen on the app's active display.
- Physical tablet/display testing remains pending.


### Image Processing Engine implementation notes (2026-12-18)

- Replaced the placeholder image processor with a non-destructive raster pipeline that reads originals and writes a separate output file.
- Added isolate-based decode, adjustment and encoding so pixel processing does not block the UI isolate.
- Added brightness, contrast, saturation, warmth, curated V1 presets (vivid, warm, cool, monochrome, sepia), rotation, horizontal mirroring and restrained softening controls.
- Edit recipes expose JSON serialization for capture metadata persistence. AI transformations remain disabled.
- The current softening control is a subtle global blur blend, not face-aware skin retouching. A dedicated editor UI, event-scoped recipe persistence and overlay/prop editor remain to be integrated.


### Digital Props & Overlay Engine implementation notes (2026-12-18)

- Added typed template overlay layers for event-owned frames, logos, decorative elements, stickers and sponsor marks, with pixel placement, dimensions, opacity, rotation and z-order.
- Overlay metadata is persisted alongside template geometry in the existing Drift template JSON field. Existing slot-only template records remain readable.
- Added event-isolated atomic storage under each event's `Templates/Overlays` workspace and a resolver that rejects paths outside the owning event.
- The compositor now applies transparent PNG overlays in ascending z-order after photo slots. New capture compositions and edited-photo recompositions both resolve and apply the active event's layers.
- Added tests for transparent overlay compositing and rejection of layers outside the print canvas.
- Operator-facing asset import, positioning controls, live preview and template overlay management UI remain to be built; the current work establishes the storage, persistence and composition engine.


### Overlay Manager v1 (2026-12-18)

- Added operator import of PNG/JPG/WebP image assets for template frames, logos, stickers, decorative elements and sponsor marks.
- Imported assets are validated, limited to 20 MB and 12,000 px per dimension, and atomically stored inside the active event's isolated template workspace.
- Added event-specific overlay layer metadata management and removal, with changes persisted to the selected template.
- Initial imported layer is scaled to fit the print canvas; precise positioning, resizing, rotation and live canvas preview are the next overlay editor iteration.


### Live Slideshow reliability update (2026-12-18)

- Fixed slideshow timer lifecycle so ordinary widget rebuilds no longer restart the rotation countdown.
- Added periodic refresh of the active event's approved gallery, allowing newly approved photos and removals to appear while the slideshow is running.
- Preserves the currently displayed photo across refreshes when it remains approved; safely clamps the index when the gallery shrinks.
- Refresh polling is cancelled when the slideshow screen is disposed.


### Custom Template Editor v1.4 (2026-12-18)

- Expanded custom template creation from preset-only layouts to a visual slot editor.
- Added a proportional print-canvas preview for both 4×6 and 2×6 formats.
- Operators can independently adjust each photo slot's X/Y position, width, height, and cover/contain fit mode.
- Slot edits are constrained to the print canvas and validated before event-scoped persistence.
- The editor uses a scrollable constrained dialog so the preview and per-slot controls remain usable on smaller displays.
- Overlap between photo slots is intentionally permitted to support layered creative layouts; operators should inspect the preview before activation.


### Template Library Management v1 (2026-12-18)

- Added event-scoped template duplication, including independent slot and overlay metadata copies while retaining references to shared event-owned overlay assets.
- Built-in layouts can be duplicated into editable custom templates without modifying the built-in source.
- Added custom template rename and delete actions with confirmation and clear operator feedback.
- Repository operations enforce event ownership, prohibit renaming/deleting built-in templates, and prevent deletion of the active template.
- Deleting a template intentionally retains overlay files because assets may be shared by other templates; orphan cleanup is deferred to a dedicated asset lifecycle feature.
- Added built-in/custom and active badges plus per-template management actions in the Template Library.


### Visual Overlay Editor v2 (2026-12-18)

- Added direct canvas selection and drag-to-position interaction for imported overlay layers, with movement constrained to the event template canvas.
- Added a visible selection outline and corner resize handle for direct visual resizing.
- Added optional aspect-ratio locking and independent height adjustment when unlocked.
- Added layer ordering controls to send an overlay backward or bring it forward; z-index remains persisted with the template.
- Canvas preview now includes photo-slot placeholders beneath the overlay stack, making it easier to judge frame and decorative placement before saving.
- Existing precise position, width, opacity and rotation sliders remain available for fine adjustments.


### Guest Kiosk Experience v1 (2026-12-18)

- Rebuilt the guest welcome screen as a branded, event-aware kiosk landing page with responsive layout, event status, experience mode, shot count, countdown and print format.
- Added a guest pre-capture instruction screen explaining the capture sequence and providing a clear transition into the camera.
- Added a dedicated guest route outside the operator-authentication guard; operator tools remain protected.
- Polished the capture screen with guest-facing pose guidance and clearer completion messaging while preserving the existing event-scoped capture workflow.


### Guest Photo Review & Delivery v1 (2026-12-18)

- Added an in-kiosk completion/review screen after the configured photo set is composed, showing the final print composition and captured-frame thumbnails.
- Added event-configured retake-last action from review; replacement capture regenerates the final composition while preserving the original capture record as unselected.
- Added guest QR delivery using the event-scoped local share server and configured expiry. Guests are told they must use the booth's Wi-Fi network.
- Added guest print request flow backed by the durable print queue, including explicit guest approval when the event uses guest-approval mode and clear submission/verification messaging.
- Added a Done action to close the completed session and return to a fresh capture session.


### Guest Looks & Filter Preview v1 (2026-12-18)

- Added guest-selectable Original, Vivid, Warm, Cool, Black & White, and Vintage/Sepia looks in the final review stage.
- Selecting a look regenerates the print composition with the active event template and overlays, then refreshes the preview.
- Processing runs through the existing isolate-based image processor. Guest edits are non-destructive: original capture files are never overwritten and preview variants are stored as separate session outputs.
- Print and QR delivery actions are disabled while a new preview is being rendered to prevent stale-output delivery.


### Guest Photo Adjustments v1 (2026-12-18)

- Added guest controls for brightness, contrast, saturation and warmth alongside the curated filter presets.
- Adjustment sliders update locally while dragging and render a refreshed print composition when released, avoiding expensive image processing on every pointer movement.
- Added a reset action that restores the neutral recipe and Original look.
- All adjustments are applied through the existing isolate-based processor to temporary variants; originals remain unchanged and the final composition continues to use the active event template and overlay stack.


### Guest Photo Editor Polish v2 (2026-12-18)

- Added per-photo editing: guests can select an individual captured frame and apply its own look, brightness, contrast, saturation and warmth without changing the other frames.
- Added a before/after composition toggle that switches between the original print composition and the latest edited output.
- Added selected-frame highlighting and numbering, plus per-photo reset controls. Neutral frames reuse their untouched originals during recomposition to reduce unnecessary image processing.
- QR delivery now respects the event's QR-sharing setting, and sharing/printing actions remain unavailable during edits or retakes to prevent stale output delivery.
- Retake flow clears the previous preview references before capture; finishing a session resets guest edit state for the next group.


### Guest Kiosk Branding & Customization v1 (2026-12-18)

- Added event-isolated guest branding metadata stored under each event's Metadata workspace, separate from the application-wide settings and other events.
- Operators can upload a custom event logo and configure welcome subtitle, ready-screen heading/subtitle, and personalized instruction introduction from Event Selection → Guest Branding.
- The guest welcome and ready screens load and display the active event's logo and custom copy, falling back to the standard kiosk wording when fields are blank.
- Logo files are stored inside the owning event workspace; branding metadata uses a staged write before replacement.


### Guest Kiosk Theme Presets v1 (2026-12-18)

- Added five event-level kiosk theme presets: Ivory & Olive, Midnight, Blush, Emerald and Champagne.
- Theme choice is stored with the owning event's guest branding metadata, preserving isolation across events and existing branding fields.
- Added an in-dialog visual swatch preview so operators can compare the selected palette before saving.
- Existing logo and copy customizations remain intact; blank fields continue to use the default kiosk content.


### Guest Kiosk Interaction & Theme Runtime v2 (2026-12-18)

- Applied all five saved event palette presets to the guest welcome and pre-capture instruction screens, including backgrounds, surfaces, accents, typography and icon treatments.
- Removed the placeholder one-pixel theme icon and made the welcome screen's attract copy rotate periodically when guests are not interacting.
- Added a 90-second inactivity return on the static pre-capture instruction screen. Pointer activity resets the countdown; entering camera capture cancels the timer so an active session is never interrupted.
- Improved the pre-capture step cards, event logo presentation, theme-aware controls and timeout messaging. The timeout currently applies only before capture; capture, editing, printing and QR flows are deliberately excluded from automatic reset.
- Full kiosk inactivity policy, configurable timeout, and physical touch-device validation remain in the final verification batch.


### Guest Session Completion & Recovery UX v1 (2026-12-18)

- Added a dedicated guest completion screen after a session is marked completed. It confirms that photos are saved, shows the final composition, and provides a clear return-to-welcome action with a 30-second automatic return.
- Session state and photo references are retained while the completion screen is visible; starting a new guest journey is separated from completing the previous session.
- Added a guarded leave-session action during capture. When an operator/guest leaves a partially completed session, the session is marked interrupted while original captures remain in the event workspace for later recovery.
- Completion and leave actions are blocked while capture, composition, editing, printing or sharing operations are active, avoiding unsafe state resets during asynchronous work.
- The existing startup crash-recovery pipeline remains responsible for recovering interrupted sessions; a dedicated operator recovery browser and one-tap resume workflow remain future work.


### Operator Session Recovery Center v1 (2026-12-18)

- Added an event-scoped recovery panel to the Operator Dashboard → Gallery for sessions marked interrupted.
- Recovery records show session ID, interruption timestamp, original photo count and preserved thumbnails; records are loaded through the active event's existing event_id-scoped query.
- Sessions with a saved final composition can be restored to the operator review queue. Restoration clears slideshow approval to prevent interrupted content from being presented automatically.
- Incomplete sessions without a final composition can be archived as abandoned without deleting original media. The UI explicitly explains that automatic in-place camera resume is not yet supported for partial sessions.
- All recovery state updates include both event ownership and current interrupted state in their SQL predicates to avoid cross-event or stale-state updates.


### Interrupted Session Resume v1 (2026-12-18)

- Added a protected Capture Studio resume entry point from the event Gallery recovery panel.
- Resume validates the requested session against the currently active event and requires the original event-owned template and matching target shot count.
- Selected original captures are rehydrated in sequence from event-scoped paths; missing originals or template mismatches stop the restore with a visible error rather than silently starting a different session.
- The existing session record is reactivated as capturing, preserving its session ID, original media and print history. New captures continue from the next unfilled slot and composition uses the session's original template and target count.
- Retakes remain available under the active event's current retake policy. Restored photo edits currently initialize to neutral guest recipes; persistent restoration of guest edit recipes and the retake allowance ledger are follow-up work.
- Full device-level camera interruption and repeated-resume validation remains part of final verification.


### Persistent Guest Edit & Retake Recovery v1 (2026-12-19)

- Guest per-photo edit recipes are now serialized into each selected capture's existing `edit_recipe_json` field whenever the guest regenerates the composition. Original photo bytes remain untouched.
- Interrupted-session restoration reads each selected capture's saved recipe and restores the guest editor controls to their prior per-photo values.
- Retake usage is reconstructed from the complete event/session-scoped capture history, counting every capture marked as a retake (including replaced retakes) so restarting the app cannot reset the configured retake allowance.
- Recipe reads tolerate missing, malformed or older JSON by falling back to a neutral edit recipe; database writes are constrained by capture, session and event IDs and selected state.
- Remaining recovery work: persist operator/editor-specific derivative metadata consistently, and validate edge cases with repeated retakes, edits and forced process termination on target devices.


### Session Integrity v1 (2026-12-19)

- Capture insertion and retake replacement now run in one SQLite transaction. A retake de-selects the previous selected capture and inserts its replacement atomically; in-memory photo state and retake usage change only after the transaction succeeds.
- New capture insertion checks that the owning event session is still in the capturing state and verifies the selected-photo count matches the expected sequence, preventing duplicate or out-of-order selected captures from rapid or stale actions.
- Guest edit recipes are persisted as one transaction. Every selected capture must still belong to the same event/session and remain selected; partial recipe writes are rolled back.
- Interrupted-session resume validates that selected capture sequence indices are contiguous, unique and within the original target count. The interrupted-to-capturing transition is conditional and must update exactly one session before UI state is restored.
- Composition, guest edit composition, completion and safe interruption now use event-scoped conditional session-state transitions and reject stale state changes.
- No build, analyzer or test run was performed in this implementation batch, per the requested deferred-verification workflow.


### Gallery & Recovery Integrity v1 (2026-12-19)

- Gallery session media now loads only currently selected photo captures, ordered by their persisted sequence. Replaced retake originals no longer appear as active guest frames.
- Each selected original is checked against its stored byte size and SHA-256 checksum when available. Missing, inaccessible, truncated, checksum-mismatched or out-of-sequence media is counted as an integrity issue and excluded from preview/edit/delivery paths.
- Composition paths are resolved and validated before they become eligible for print or QR sharing; missing or invalid compositions are not exposed as delivery targets.
- Gallery cards display the persisted selected-photo count and a visible media/sequence warning. Mark Reviewed and slideshow approval are blocked when integrity issues are present; slideshow approval also rejects interrupted and abandoned sessions.
- Interrupted-session resume is disabled when the recovery record contains media or sequence integrity issues, while archive remains available without deleting source files.
- Operator review, slideshow approval and archive updates now include event ownership and allowed-state predicates, and only invalidate the gallery after exactly one row changes.
- No build, analyzer or test run was performed in this batch, per the deferred-verification workflow.


### Print Workflow Reliability v1 (2026-12-19)

- Print enqueue validates event/session ownership and resolves only non-absolute source paths inside the owning event workspace. Idempotency includes source, format and copy count; explicit reprints retain independent job identities.
- Queue claims run in a SQLite transaction with conditional event/job/status predicates. Targeted processing ensures approval cannot accidentally submit another event's oldest pending job.
- Approve, cancel and retry transitions are event-scoped, conditional on allowed prior states, and require exactly one affected row. Manual retries are bounded; verification-required jobs cannot be blindly retried.
- Missing sources fail before printer submission. Adapter exceptions after handoff become needsVerification because physical output may be ambiguous; crash recovery continues to flag interrupted printing rather than resubmitting it.
- Operator actions now target the selected job and event. Guest requests retain idempotent enqueue and explicit approval.
- Build, analyzer and tests remain deferred to the final verification pass.


### Printer Configuration & Hardware Readiness v1 (2026-12-19)

- Added persistent local printer profiles using the existing printer_settings table: display name, model/identifier, adapter type, supported paper selection metadata, cut preference, default selection and last service-check timestamp.
- Added profile create/edit/default/delete flows in the operator Printer tab, with validation and transactional default switching. Deleting the default selects a remaining profile when available.
- Added an Android print-service readiness action and surfaced adapter support, supported output formats and hardware completion telemetry limitations.
- Important boundary: Android's current system print integration still invokes the OS print dialog per job; saved profiles record operator configuration but do not claim direct printer pairing, discovery, cut control or hardware status telemetry. Vendor SDK integration remains a separate phase.
- Build, analyzer and tests remain deferred to the final verification pass.


### Event Operations & Session Analytics v1 (2026-12-19)

- Added event-scoped SQL aggregate analytics for total, completed, interrupted, abandoned and active sessions; photo/video captures; retake count; and average duration for completed sessions with valid positive timestamps.
- Added print outcome and queue counts for completed, failed, cancelled, pending/in-flight, awaiting approval and needs-verification jobs.
- Added active share-link and recorded download totals, plus lightweight capture metadata integrity warnings.
- Added an Operator Overview operations panel with session throughput, print outcomes, guest sharing and actionable attention indicators. Analytics are read-only and do not mutate event state.
- All queries filter by the selected event; capture integrity warning aggregation joins captures to sessions on both session and event identifiers.
- Build, analyzer and tests remain deferred to the final verification pass.

# Database & Storage Design — Indian Booths Studio

**Document Status:** Draft v1.0 (Assignment 1)  
**Engine:** SQLite (via `drift` + `sqlite3`) in WAL mode (`PRAGMA journal_mode = WAL; PRAGMA foreign_keys = ON;`)  
**Rule:** Large binary media (photos, videos, template PNGs) are stored exclusively on the local file system; SQLite stores metadata, relative paths, SHA-256/byte integrity metadata, and state transitions.

---

## 1. Entity-Relationship Overview

```text
events (1) ──────< (1) event_settings
  │
  ├──────< (N) event_templates >────── (N) templates (1) ──────< (N) template_assets
  │
  ├──────< (N) sessions (1) ──────< (N) captures
  │              │
  │              ├──────< (N) print_jobs >────── (1) printer_settings (optional ref)
  │              │
  │              └──────< (N) sharing_records
  │
  └──────< (N) print_jobs

application_settings (singleton / key-value config table)
```

---

## 2. Table Specifications

### 2.1 `events`
Isolates every event workspace.

| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4 |
| `name` | `TEXT` | `NOT NULL` | Display name (e.g., "Sharma Wedding Reception") |
| `event_type` | `TEXT` | `NOT NULL` | `wedding`, `corporate`, `party`, `exhibition`, `custom` |
| `event_date` | `INTEGER` | `NOT NULL` | UTC epoch millis |
| `workspace_dir` | `TEXT` | `NOT NULL UNIQUE` | Relative path under `events/<id>` |
| `status` | `TEXT` | `NOT NULL` | `draft`, `active`, `paused`, `archived` |
| `created_at` | `INTEGER` | `NOT NULL` | UTC epoch millis |
| `updated_at` | `INTEGER` | `NOT NULL` | UTC epoch millis |

*Indexes:* `idx_events_status_date (status, event_date DESC)`

### 2.2 `event_settings`
1-to-1 configuration scoped strictly to an event.

| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `event_id` | `TEXT` | `PRIMARY KEY, FK -> events.id ON DELETE CASCADE` | |
| `experience_mode` | `TEXT` | `NOT NULL` | `standard`, `strip`, `magazine`, `vintage`, `mirror`, `video` |
| `photos_per_session` | `INTEGER` | `NOT NULL DEFAULT 4` | Configurable (`>= 1`) |
| `countdown_seconds` | `INTEGER` | `NOT NULL DEFAULT 3` | Seconds before capture |
| `inter_shot_delay_seconds` | `INTEGER` | `NOT NULL DEFAULT 2` | Delay between shots |
| `allow_retakes` | `INTEGER` | `NOT NULL DEFAULT 1` | Boolean (`0`/`1`) |
| `max_retakes` | `INTEGER` | `NOT NULL DEFAULT 2` | Max retakes per session |
| `video_duration_seconds` | `INTEGER` | `NOT NULL DEFAULT 15` | For video booth mode |
| `print_format` | `TEXT` | `NOT NULL DEFAULT 'standard_4x6'` | `standard_4x6`, `strip_2x6` |
| `default_print_copies` | `INTEGER` | `NOT NULL DEFAULT 1` | `1..10` |
| `print_approval_mode` | `TEXT` | `NOT NULL DEFAULT 'guest'` | `guest`, `operator` |
| `slideshow_enabled` | `INTEGER` | `NOT NULL DEFAULT 1` | Boolean |
| `slideshow_interval_seconds` | `INTEGER` | `NOT NULL DEFAULT 5` | Seconds per slide |
| `qr_sharing_enabled` | `INTEGER` | `NOT NULL DEFAULT 1` | Boolean |
| `qr_expiry_minutes` | `INTEGER` | `NOT NULL DEFAULT 120` | Token TTL |
| `updated_at` | `INTEGER` | `NOT NULL` | |

### 2.3 `templates`
Reusable template definitions (built-in or custom uploaded).

| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4 |
| `event_id` | `TEXT` | `NULLABLE, FK -> events.id ON DELETE CASCADE` | `NULL` = global/built-in; non-null = event-scoped |
| `name` | `TEXT` | `NOT NULL` | Template name |
| `source_type` | `TEXT` | `NOT NULL` | `builtin`, `uploaded` |
| `print_format` | `TEXT` | `NOT NULL` | `standard_4x6`, `strip_2x6` |
| `canvas_width_px` | `INTEGER` | `NOT NULL` | e.g., `1200` or `600` |
| `canvas_height_px` | `INTEGER` | `NOT NULL` | e.g., `1800` |
| `dpi` | `INTEGER` | `NOT NULL DEFAULT 300` | Target print DPI |
| `slots_json` | `TEXT` | `NOT NULL` | JSON array of `PhotoSlotSpec` + `TextSlotSpec` |
| `is_active` | `INTEGER` | `NOT NULL DEFAULT 1` | Boolean |
| `created_at` | `INTEGER` | `NOT NULL` | |

### 2.4 `template_assets`
Tracks physical PNG/JPG files belonging to a template.

| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4 |
| `template_id` | `TEXT` | `NOT NULL, FK -> templates.id ON DELETE CASCADE` | |
| `asset_role` | `TEXT` | `NOT NULL` | `background`, `overlay`, `thumbnail`, `prop` |
| `relative_path` | `TEXT` | `NOT NULL` | Path relative to storage root |
| `mime_type` | `TEXT` | `NOT NULL` | `image/png`, `image/jpeg` |
| `width_px` | `INTEGER` | `NOT NULL` | |
| `height_px` | `INTEGER` | `NOT NULL` | |
| `byte_size` | `INTEGER` | `NOT NULL` | |
| `checksum_sha256` | `TEXT` | `NOT NULL` | Integrity check |

### 2.5 `sessions`
Guest capture session records supporting crash recovery.

| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4 |
| `event_id` | `TEXT` | `NOT NULL, FK -> events.id ON DELETE CASCADE` | |
| `template_id` | `TEXT` | `NULLABLE, FK -> templates.id ON DELETE SET NULL` | Selected template |
| `session_type` | `TEXT` | `NOT NULL` | `photo`, `video` |
| `target_shot_count` | `INTEGER` | `NOT NULL` | Expected frame count |
| `state` | `TEXT` | `NOT NULL` | `started`, `capturing`, `reviewing`, `composing`, `awaiting_print`, `completed`, `interrupted`, `abandoned` |
| `final_composition_path` | `TEXT` | `NULLABLE` | Relative path to 300 DPI print image |
| `preview_composition_path` | `TEXT` | `NULLABLE` | Relative path to screen preview |
| `approved_for_slideshow` | `INTEGER` | `NOT NULL DEFAULT 0` | Boolean |
| `started_at` | `INTEGER` | `NOT NULL` | |
| `completed_at` | `INTEGER` | `NULLABLE` | |
| `recovered_from_crash` | `INTEGER` | `NOT NULL DEFAULT 0` | Flagged on recovery |

*Indexes:* `idx_sessions_event_state (event_id, state, started_at DESC)`

### 2.6 `captures`
Individual original, edited, or video captures within a session.

| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4 |
| `session_id` | `TEXT` | `NOT NULL, FK -> sessions.id ON DELETE CASCADE` | |
| `event_id` | `TEXT` | `NOT NULL, FK -> events.id ON DELETE CASCADE` | Redundant FK for fast isolated event queries |
| `sequence_index` | `INTEGER` | `NOT NULL` | 0-based shot slot |
| `media_type` | `TEXT` | `NOT NULL` | `photo`, `video` |
| `original_path` | `TEXT` | `NOT NULL` | Immutable original file path |
| `edited_path` | `TEXT` | `NULLABLE` | Non-destructive edited file path |
| `edit_recipe_json` | `TEXT` | `NULLABLE` | Brightness/contrast/saturation/filter/props params |
| `is_selected` | `INTEGER` | `NOT NULL DEFAULT 1` | Whether included in final composition |
| `is_retaken` | `INTEGER` | `NOT NULL DEFAULT 0` | Historical audit if replaced by retake |
| `width_px` | `INTEGER` | `NOT NULL` | |
| `height_px` | `INTEGER` | `NOT NULL` | |
| `byte_size` | `INTEGER` | `NOT NULL` | |
| `created_at` | `INTEGER` | `NOT NULL` | |

*Indexes:* `idx_captures_session_seq (session_id, sequence_index)`

### 2.7 `print_jobs`
Durable, idempotent print queue.

| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4 |
| `event_id` | `TEXT` | `NOT NULL, FK -> events.id ON DELETE CASCADE` | |
| `session_id` | `TEXT` | `NOT NULL, FK -> sessions.id ON DELETE CASCADE` | |
| `printer_id` | `TEXT` | `NULLABLE, FK -> printer_settings.id ON DELETE SET NULL` | |
| `idempotency_key` | `TEXT` | `NOT NULL UNIQUE` | Prevents duplicate spooler submission |
| `source_file_path` | `TEXT` | `NOT NULL` | Print-ready asset path |
| `print_format` | `TEXT` | `NOT NULL` | `standard_4x6`, `strip_2x6` |
| `copies` | `INTEGER` | `NOT NULL DEFAULT 1` | Requested quantity |
| `status` | `TEXT` | `NOT NULL` | `awaiting_approval`, `pending`, `processing`, `printing`, `needs_verification`, `completed`, `failed`, `cancelled` |
| `status_detail` | `TEXT` | `NULLABLE` | Honest driver/spooler note |
| `retry_count` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `error_message` | `TEXT` | `NULLABLE` | |
| `is_reprint` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `created_at` | `INTEGER` | `NOT NULL` | |
| `updated_at` | `INTEGER` | `NOT NULL` | |
| `completed_at` | `INTEGER` | `NULLABLE` | |

*Indexes:* `idx_print_jobs_status (event_id, status, created_at ASC)`

### 2.8 `printer_settings`
Persisted printer profiles & calibration per device.

| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4 |
| `display_name` | `TEXT` | `NOT NULL` | e.g., "DNP DS620 (USB)" |
| `adapter_type` | `TEXT` | `NOT NULL` | `os_spooler`, `dnp_sdk`, `hiti_sdk`, `citizen_sdk`, `ipp_network` |
| `hardware_identifier` | `TEXT` | `NOT NULL` | OS queue name / USB VID:PID / IP |
| `paper_size` | `TEXT` | `NOT NULL DEFAULT '4x6'` | |
| `cut_mode` | `TEXT` | `NOT NULL DEFAULT 'standard'` | `standard`, `2inch_cut` |
| `color_profile` | `TEXT` | `NULLABLE` | ICC / calibration tag |
| `is_default` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `last_connected_at` | `INTEGER` | `NULLABLE` | |

### 2.9 `sharing_records`
Local QR download tokens & audit trail.

| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `id` | `TEXT` | `PRIMARY KEY` | UUID v4 |
| `event_id` | `TEXT` | `NOT NULL, FK -> events.id ON DELETE CASCADE` | |
| `session_id` | `TEXT` | `NOT NULL, FK -> sessions.id ON DELETE CASCADE` | |
| `token` | `TEXT` | `NOT NULL UNIQUE` | Cryptographically random 128-bit URL-safe token |
| `target_file_path` | `TEXT` | `NOT NULL` | Relative path to deliverable |
| `share_channel` | `TEXT` | `NOT NULL` | `local_qr`, `airdrop`, `android_share` |
| `download_count` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `expires_at` | `INTEGER` | `NOT NULL` | UTC epoch millis |
| `revoked` | `INTEGER` | `NOT NULL DEFAULT 0` | |
| `created_at` | `INTEGER` | `NOT NULL` | |

*Indexes:* `idx_sharing_token (token)`

### 2.10 `application_settings`
Global operator & app settings.

| Column | Type | Constraints | Notes |
| :--- | :--- | :--- | :--- |
| `key` | `TEXT` | `PRIMARY KEY` | Setting key |
| `value_json` | `TEXT` | `NOT NULL` | Typed JSON payload |
| `updated_at` | `INTEGER` | `NOT NULL` | |

Keys include: `active_event_id`, `operator_pin_hash`, `operator_pin_salt`, `local_server_port`, `low_storage_threshold_mb`, `auto_recover_sessions`, `external_display_enabled`, `telemetry_opt_in` (false).

---

## 3. Migration & Recovery Strategy

1. **Versioned Schema Migrations:** Managed by Drift's `schemaVersion` + explicit `MigrationStrategy(onCreate, onUpgrade, beforeOpen)`. Every migration is tested in unit tests using in-memory SQLite fixtures.
2. **Startup Integrity & Crash Recovery:**
   - Enable `PRAGMA foreign_keys = ON`.
   - Query `sessions` in non-terminal states (`started`, `capturing`, `reviewing`, `composing`) -> mark as `interrupted` with `recovered_from_crash = 1` and surface in Operator Dashboard for recovery or safe discard.
   - Query `print_jobs` in `printing` or `processing` -> transition `printing` jobs to `needs_verification` (never auto-reprint blindly) and `processing` jobs back to `pending`.
   - Verify file existence for referenced compositions before rendering galleries; log missing files explicitly rather than crashing.

---

## 4. Storage Management & Backup Architecture

- **Quota Monitoring:** Periodically poll free disk space on the workspace partition.
  - `< 2 GB` free: Warning banner in Operator Dashboard.
  - `< 500 MB` free: Block starting new Guest sessions until operator frees space or archives older events.
- **Event Archival / Export:** Package an event's JSON manifest (`event_export.json`) + `compositions/` + `originals/` + `videos/` into a deterministic folder or ZIP archive for operator backup.
- **Safe Deletion:** Soft-delete / confirmation-gated hard delete with scoped path verification ensuring deletion can never escape `<storage_root>/events/<event_id>/`.

# Unified account implementation plan

**Goal:** Implement the approved unified public account specification.
**Spec:** docs/superpowers/specs/2026-10-02-unified-account-design.md
**Architecture:** Keep profile.role for compatibility and admin distinction. Authorize public capabilities using participant IDs, with a separate session activeMode driving Flutter shells and queries.
**Constraints:** Preserve all existing uncommitted work and previous migrations. No deployment, account merging, or unrelated redesign.

- [ ] Backend and database: cover both legacy public roles for listings, rentals, transitions and reviews; optional request mode filter; participant detail access; suspension/admin isolation. Add replacement functions and rollback definitions preserving locks, conflicts, retries and transition guards. Run backend tests.
- [ ] Frontend session and navigation: activeMode defaults from profile role; login opens mode selection for public accounts; registration creates the account before choosing mode; profile switch replaces stack. Send mode on request queries and guard stale responses in all mode-dependent state. Cover navigation, identity/token preservation and stale loads.
- [ ] Authentication: reproduce parsing failure through local HTTP fixture; capture only endpoint/status/content-type/shape diagnostics; distinguish valid API credential errors, non-JSON HTTP failures and malformed success; validate complete user before token assignment. Check configured endpoint against available backend.
- [ ] Verify: focused and full backend/Flutter checks, database execution where available, independent review. Document deployment database/backend/frontend and rollback; explicitly report unavailable deployed/device verification.

Review focus: missing registration role compatibility; admin isolation; suspended transaction participants; late write responses after switching; no token mutation on invalid payload.

## Execution record

- [x] Backend API and compatibility migration/rollback implemented; 155 backend tests passed.
- [x] Frontend modes, registration/login routing, navigation-stack replacement and provider guards implemented.
- [x] Authentication response handling tested through local HTTP fixtures and sanitized live-backend invalid-login probe.
- [x] Final automated verification: 70 Flutter tests passed, analysis clean, diff whitespace check clean. Independent review completed and stale notification finding fixed with regression coverage.
- [ ] Live database execution and deployed-device end-to-end verification: unavailable; migration not applied and deployed error not claimed fixed.

Ruling: preserve the existing dirty workspace and leave all changes uncommitted, including prior migration edits. Keep existing navigation, provider and visual patterns; add no routing dependency or redesign. Notification audience is derived from existing event keys because this schema has no stored audience column. Review data stays account-wide because it is not mode-dependent. No safe disposable PostgreSQL database was available, so SQL execution proof remains explicitly outstanding.

# RentMark unified account and login diagnostics

## Approved direction

Use one account and one login for renting and listing items. Keep Log in and
Create account on the welcome screen. Renter and Owner are operating modes;
administrator access remains a separate privileged account type.

## User flow

After successful public-account login, show the existing role selection screen
adapted to say "Choose your mode" and "You can switch anytime from your profile."
Registration creates one public account, then chooses its initial mode. Add
"Switch to Owner mode" or "Switch to Renter mode" to the current user's profile.
Switch without another login and replace the navigation stack with the selected
shell. Keep the same identity, profile, listings, rentals, and reviews. Admins
continue to their existing dashboard without public mode selection.

## Account and authorization

Retain the existing profile role column for compatibility and admin distinction;
existing renter and owner accounts both gain public renting and listing access.
Store active mode separately in frontend session state, initially using the
existing role as the default. Do not rewrite profile role to switch modes.
Existing clients may continue sending the registration role field.

Replace exclusive renter/owner permission checks in API routes and database
functions with public-account eligibility plus transaction participation checks.
Only the listing owner can manage a listing. Only the request owner can approve,
reject, hand over, or complete its return; only its renter can request return or
review it. Reject self-rental, suspended accounts, and unauthorized participants.
Retain date-conflict, availability, retry-key, and transition protections.

Add an optional renter/owner filter to request listing, defaulting to the legacy
profile role when omitted. Request detail access checks either participant ID.
Frontend request lists explicitly send the active mode. Notifications use their
existing audience to populate each mode, keeping unread state associated with
the account. Reset or reload mode-dependent providers when switching and ignore
late responses from the previous mode.

## Database compatibility

Add a new migration replacing affected rental and review functions; do not edit
previous migrations. Preserve existing account IDs and all transaction records.
Record rollback function definitions and document deployment order: database,
backend, then frontend. Rolling back restores exclusive-role behavior without
deleting accounts or transactions created after deployment.

## Login failure investigation and handling

Observed: AuthApiService decodes JSON before checking response status. Its
FormatException handler produces the reported invalid-response message. The
actual failing HTTP status, content type, response shape, and server logs have
not been captured, so the underlying server or URL problem remains unconfirmed.

Capture sanitized diagnostics without passwords, tokens, or full response
bodies. Check the configured API endpoint against the running backend. Handle
non-JSON HTTP failures using their status, preserve valid API error details,
validate successful authentication payloads, and assign tokens only after the
complete user payload passes validation. Distinguish bad credentials, server
failure, and malformed successful responses. Do not hide failures with mock
login or claim the deployed error is fixed without reproducing it.

## Verification and completion

Prove one public identity can create a listing and rent another user's item,
switch modes without reauthentication, and see the appropriate requests and
notifications. Cover existing renter/owner accounts, registration, admin
isolation, suspension, self-rental rejection, unauthorized status changes,
review eligibility, and stale responses after mode switching.

Test authentication with valid JSON success, JSON credential errors, HTML or
empty error responses, and malformed success payloads. Run focused backend and
Flutter checks and database-function verification where a database is available.
Report unavailable device or deployed-backend verification explicitly.

Preserve existing uncommitted work. No account merging, automatic identity
verification, new registration requirements, or unrelated UI redesign is in scope.

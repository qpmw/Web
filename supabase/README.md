# SpeciSite Supabase database

This folder contains the five migration files added during the December 29, 2026 hardening work.

## Migration history caveat

The connected Supabase database reports 23 applied migrations. The first 18 migrations predate this repository mirror and their original SQL has not yet been exported into this folder. The five migrations added during the hardening work are present here.

Do not use this repository alone to recreate, reset, or provision a replacement database yet. Before doing that, export the current schema, policies, triggers, functions, grants, and extension configuration from the live project and reconcile it with the original 18 migration records. The migration names in Supabase history are not a substitute for their SQL source.

## Deployment rules

- Keep future applied migrations in this repository in timestamp order.
- Do not edit an already-applied migration to change production history; add a new corrective migration instead.
- Keep service-role keys, Arvan S3 credentials, AI-provider keys, and payment secrets out of source control.
- All exposed tables must have RLS and explicit grants. Policies and SQL grants are both required.
- Do not store user website HTML on the SpeciSite application origin. User-published code must be served from an isolated origin with an explicit security boundary.
- Keep financial events and audit history append-only. Corrections should be compensating entries, not silent edits.

## Platform controls

`platform_settings` is a singleton control plane for maintenance mode and feature kill-switches. It deliberately contains only non-secret operational flags.

- `read_only_mode` is enforced by database triggers on the current writable application tables.
- `registrations_enabled` is enforced by a trigger on `auth.users`; `maintenance_mode` and `read_only_mode` also block new account creation.
- `payments_enabled` blocks creation of new rows in `site_payments`.
- Site creation and publishing remain disabled and are not yet wired to complete user-facing server paths. The upload switch is enforced by the Arvan bridge, but that bridge is still administrator-only; the full per-user storage API and quota enforcement are not built. AI remains disabled until its gateway exists.
- Maintenance mode still needs to be checked by the website router and every relevant backend/API path before it can be considered a full maintenance mode.

`admin_audit_log` is append-only for application roles. The registered administrator can read it; the client roles cannot insert, update, or delete records. Its actor UUID is historical and has no foreign key, so deleting an Auth user cannot rewrite prior audit records. Triggers record changes to platform settings and the internal platform page repository.

## Verification

Run the security smoke test in `tests/platform_controls_security_test.sql` after applying the migrations. Also test the live API using an anonymous request, a normal signed-in user, and the registered administrator. A SQL catalog test alone does not replace end-to-end authorization tests.

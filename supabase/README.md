# SpeciSite Supabase database

This folder tracks the database migrations applied to the connected Supabase project.

## Deployment rules

- Keep every applied migration in this repository in timestamp order.
- Do not edit an already-applied migration to change production history; add a new corrective migration instead.
- Keep service-role keys, Arvan S3 credentials, AI-provider keys, and payment secrets out of source control.
- All exposed tables must have RLS and explicit grants. Policies and SQL grants are both required.
- Do not store user website HTML on the SpeciSite application origin. User-published code must be served from an isolated origin with an explicit security boundary.
- Keep financial events and audit history append-only. Corrections should be compensating entries, not silent edits.

## Platform controls

`platform_settings` is a singleton control plane for maintenance mode and feature kill-switches. It deliberately contains only non-secret operational flags. The public status view exposes only those fields.

`admin_audit_log` is append-only. The registered administrator can read it; the client roles cannot insert, update, or delete records. Triggers record changes to platform settings and the internal platform page repository.

## Verification

Run the security smoke test in `tests/platform_controls_security_test.sql` after applying the migrations. Also test the live API using an anonymous request, a normal signed-in user, and the registered administrator. A SQL catalog test alone does not replace end-to-end authorization tests.

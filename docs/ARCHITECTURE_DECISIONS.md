# SpeciSite — additional architecture requirements

This document records platform requirements that are easy to miss when implementing the feature checklist. They are design constraints, not claims that the features are already live.

## 1. Treat user-published code as untrusted

- Never execute a customer's HTML, CSS, or JavaScript in the SpeciSite application document.
- Keep live preview in a sandboxed iframe without `allow-same-origin`; do not combine `allow-scripts` and `allow-same-origin` on content served from the platform origin.
- Publish customer sites on an isolated serving origin (for example, a dedicated sites subdomain) with no SpeciSite session cookies, API keys, or privileged browser storage.
- Validate `postMessage` origin and message shape. Restrict top navigation, popups, downloads, forms, and external resource loading according to the product's policy.
- Keep the serving layer separate from the editor and account dashboard. This is required for account isolation, predictable CSP, and search-engine delivery.

## 2. Reconcile the current application and database contracts before extending the UI

The current GitHub `index.html` references the REST table `pages` and RPCs such as `get_my_account_status` and `get_public_page_status`. The connected `main-db` project currently exposes SpeciSite tables named `site_pages`, `site_profiles`, `site_admins`, and related `site_*` tables; the referenced `pages` table and RPCs were not found in the inspected database.

Do not deploy the GitHub frontend as the canonical production client until its table names, RPCs, and Edge Function calls are reconciled with the actual database schema. Keep one documented contract and generate typed client definitions from it.

## 3. Multi-tenant website model

Use explicit ownership on every customer resource. The next domain model should separate:

- `user_sites`: owner, stable site ID, unique subdomain slug, lifecycle status, visibility, moderation status, selected template, locale, and timestamps.
- `user_site_pages`: site ID, route/slug, title, draft/published state, SEO metadata, document schema version, and source references.
- `site_releases`: immutable published releases, release hash, asset manifest, deploy status, and rollback pointer.
- `site_domains`: requested domain, verification status, DNS records, TLS status, renewal state, and primary-domain flag.
- `storage_objects`: owner, site ID, object key, original name, detected MIME type, actual byte count, checksum, scan status, visibility, and deletion state.

Do not use a client-supplied owner ID or storage key as an authorization decision. Enforce ownership in RLS and re-check it in trusted server functions.

## 4. Enforce resource quotas atomically

- Keep purchased resource cards as immutable entitlements with their own purchase time, activation time, expiry, quantity, and status.
- Calculate available capacity from unexpired entitlements, grouped by resource type.
- Reserve quota transactionally before creating an upload authorization. A frontend-calculated remaining balance is display-only and must never authorize an upload.
- After upload, verify the real object size, content type, and checksum from Object Storage before finalizing usage.
- Use idempotency keys for retries and compensation for failed uploads.
- On expiry, stop new usage according to policy but do not silently delete a customer's existing files. Provide export and renewal/grace-period behavior.

## 5. Financial correctness

Before accepting real money, add a ledger instead of treating a mutable balance as the source of truth:

- Payment orders and attempts with unique provider references.
- Signed webhook verification, replay protection, idempotency, and reconciliation.
- Append-only, double-entry ledger transactions for wallet credits, debits, gifts, donations, resource purchases, refunds, and chargebacks.
- Separate payment settlement from entitlement activation. Only a verified successful payment can create a resource entitlement or activate Pro.
- Store integer minor currency units, ISO currency codes, provider, country/region, and audit metadata.
- Never let the browser mark an order paid or set a balance.

## 6. AI service gateway

- Keep provider API keys server-side only.
- Route generation through a backend gateway that checks account status, Pro status, per-user quotas, rate limits, and cost budgets.
- Record input/output token usage and provider cost as usage events.
- Apply request size limits, timeout limits, output size limits, and cancellation.
- Treat generated HTML and uploaded reference material as untrusted. Preview in the isolated sandbox and require explicit publish action.
- Keep model/provider configuration replaceable so the platform is not locked to one vendor.

## 7. Reliability, backups, and operations

- Back up Postgres and Object Storage independently. A database backup does not restore files in Arvan.
- Define recovery objectives (RPO/RTO), perform restore drills, and keep a backup outside the primary provider when practical.
- Add health checks for the database, Object Storage, domain router, email/SMS provider, AI gateway, and payment providers.
- Add alerting for failed deployments, storage quota exhaustion, repeated payment webhook failures, suspicious login activity, and unusual traffic.
- Apply the `platform_settings` maintenance and kill-switch flags in every relevant backend path; the database flags alone do not pause application operations.
- Keep an append-only deployment and administrator audit trail.

## 8. Security and abuse controls

- Require MFA for the administrator and provide session/device review and revocation.
- Add rate limits and abuse detection to sign-up, login, AI generation, file upload, email, SMS, and payment endpoints.
- Quarantine uploads until type validation and malware scanning complete. Do not trust a filename or browser MIME type.
- Prevent open redirects, SSRF, path traversal, cross-tenant object access, and unbounded resource consumption.
- Use per-service credentials with least privilege; rotate credentials and never commit secrets.
- Add content reporting, moderation review, block/appeal workflow, and an abuse contact process.

## 9. SEO, accessibility, and localization

- Deliver published pages as independent crawlable documents; an SPA wrapper or `srcdoc` iframe is not a complete SEO publishing strategy.
- Generate per-page title/description, canonical URL, sitemap, robots rules, structured data, redirects, and useful 404 responses.
- Keep editor and template components keyboard-accessible, responsive, and screen-reader friendly.
- Use translation keys, locale-aware dates/numbers/currencies, and per-site language and text direction (LTR/RTL) from the start.

## 10. Privacy and legal operations

Before public launch, prepare privacy and terms documents, acceptable-use rules, data export/deletion workflows, retention rules, cookie/analytics consent where required, subprocessors disclosure, abuse reporting, refund/cancellation terms, and payment-provider eligibility checks for the business's actual country and entity.

## Suggested next implementation order

1. Reconcile GitHub frontend with the live Supabase schema and document the single API contract.
2. Build customer-site ownership tables and RLS tests.
3. Build isolated preview and publishing origins plus the domain router.
4. Implement object metadata, quota reservations, and post-upload verification.
5. Build the visual editor and versioned document model.
6. Implement AI gateway and metering.
7. Implement the ledger, payment providers, gift cards, and resource entitlements.
8. Add admin, moderation, analytics, backup/restore, and operational dashboards.

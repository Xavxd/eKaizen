# Supabase organization dashboard setup

The organization dashboard requires the migration in `migrations/20261210000000_organization_dashboard.sql`.
Run it in the Supabase SQL Editor before testing the organization workflows. The browser app uses
the RPC functions from that migration; the tables themselves have row-level security enabled and
are not directly readable by client roles.

## Organization onboarding

1. Submit an organization access request through the organization form.
2. In the Supabase Table Editor, review `public.ekaizen_organizations` and change the request's
   `status` from `pending` to `approved`.
3. The contact must create or sign in to a regular eKaizen account using the same, email-confirmed
   address. The first successful sign-in claims the organization as its owner.
4. The owner can invite staff from the organization dashboard. Invited staff receive a Supabase
   sign-in link and must use the invited email address. Invitations expire after seven days.

Approval is intentionally a Supabase-admin task; no public client function can approve an
organization or assign an owner.

## Activity verification and points

Activity codes are issued by `ekaizen_issue_activity_code`, expire after five minutes, and are
revoked when a replacement is issued. An eligible organization's operator verifies the code with
`ekaizen_verify_activity_code`; verification is single-use and writes the points ledger in the same
database transaction.

The migration seeds starter awards of 10 points for recycling, 5 for public transport, and 15 for
campaign activities. Adjust `public.ekaizen_activity_rules` in the Supabase SQL Editor to change
those values or which organization types can verify each activity.

Camera scanning uses the browser's `BarcodeDetector` API and requires HTTPS or localhost. The
dashboard also accepts a copied activity code or QR payload when camera scanning is unavailable.

## Reward redemption

Members can claim an active partner reward from the personal dashboard. The server checks the
current balance and deducts the points when issuing a one-use QR/code. The code remains valid until
the member cancels it or staff from that same organization verifies it. Cancelling an unused code
refunds its points; a redeemed code cannot be reused or refunded. Organization owners, admins, and
operators can scan the reward QR or enter its `RDM-` code in the organization dashboard.

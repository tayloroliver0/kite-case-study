# Security model

KITE is multi-tenant: many customers share one database. The design rule is that isolation is enforced where the data lives, not only in application code.

## Workspace isolation

- Every business table carries a workspace id.
- Row-level security is enabled, and policies check the signed-in user's membership in that workspace.
- Access has two levels: workspace member and workspace admin. Admin-only actions (editing members, managing automations, deleting leads, managing integration credentials) have their own policies.
- The helper `is_workspace_admin` is a `SECURITY DEFINER` function with a pinned `search_path`, so policies can check admin status without exposing the memberships table.

## Secrets

| Secret | How it is protected |
|---|---|
| Per-workspace inbound webhook secret | The column's `SELECT` is revoked from the `authenticated` and `anon` roles. Admins read it through a `SECURITY DEFINER` function that checks admin membership first. |
| Integration credentials | Policies on the credentials table require an admin of the connection's workspace. A separate policy lets edge functions use the service role. |
| Automation secret header | Members read automations through a view that returns the header name to admins only and does not include the secret value at all. |
| Service-role and third-party API keys | Not stored in the repository or the database. Edge functions read them from environment variables at runtime. |

Views are created with `security_invoker`, so the caller's own row-level policies apply through the view. Several migrations replace earlier versions of the `workspaces_member` and `automations_safe` views as the design was tightened, which is why the migration list shows repeated fixes.

## Outbound webhooks

Customers can point automations at their own URLs. To stop that becoming a way to reach internal services, the SLA scan only calls `https` URLs and rejects localhost, loopback, link-local and the private ranges `10.x`, `172.16-31.x` and `192.168.x`.

## Scheduled jobs

The scan endpoint checks a shared-secret header before doing anything. The demo cleanup job runs inside the database as a `SECURITY DEFINER` function.

## Public demo

Demo workspaces are flagged, expire, and are deleted by an hourly job. Creation is tracked per IP address and per user in a rate-limit table.

## What I would still improve

- Automation secret values are stored in an ordinary text column. Access is restricted to admins, but they are not encrypted at the column level.
- The webhook check matches on the URL's host text. I have not confirmed that it also covers a public hostname that resolves to a private address, and that is worth testing.
- A public Supabase anon key appears in the client code. That is how Supabase is designed to work: it carries no privilege beyond what the row-level policies grant. It does mean those policies are the real boundary, so they deserve tests.

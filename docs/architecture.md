# Architecture

## Components

```mermaid
flowchart TB
    subgraph Client
        UI["React app"]
    end
    subgraph Supabase
        AUTH["Auth"]
        DB[("Postgres with row-level security")]
        EF["Edge functions"]
        CRON["pg_cron and pg_net"]
    end
    subgraph External
        MAKE["Make.com scoring scenario"]
        AI["OpenAI API"]
        WA["WhatsApp Cloud API"]
        GS["Google Sheets API"]
        HOOKS["Customer webhooks: Slack, Zapier, n8n, Make"]
        MAIL["Resend email"]
    end
    UI --> AUTH
    UI --> DB
    UI --> EF
    CRON --> EF
    EF --> DB
    EF --> MAKE
    EF --> AI
    EF --> WA
    EF --> GS
    EF --> HOOKS
    EF --> MAIL
```

The browser talks to Postgres directly for ordinary reads and writes, with row-level security deciding what each user can see. Anything that needs a privileged key or an outside service goes through an edge function, so service credentials never reach the client.

## Edge functions

Grouped by what they do.

| Group | Functions |
|---|---|
| Intake | `ingest-lead`, `contact-submit`, `request-access`, `sheets-import`, `sheets-preview`, `whatsapp-inbound`, `whatsapp-intake`, `kite-wa-inbound`, `whatsapp-transcribe` |
| Qualification | `qualify-lead`, `generate-questions`, `analyze-transcript` |
| Routing and automation | `assign-owner`, `dispatch-automation`, `sla-scan` |
| Google Sheets | `sheets-oauth-start`, `sheets-oauth-callback`, `sheets-oauth-finalize`, `sheet-create`, `sheets-append` |
| Workspaces and access | `bootstrap-workspace`, `create-invite`, `accept-invite`, `rotate-ingest-secret` |
| Demo | `demo-bootstrap`, `demo-reset` |

`qualify-lead` forwards the lead to a Make.com scenario and returns the score fields it gets back. `sla-scan` is called on a schedule, not by users.

## Data model

Tables referenced by the migrations:

| Table | Purpose |
|---|---|
| `workspaces` | One per customer. Holds the inbound webhook secret and the demo flags. |
| `memberships` | Which user belongs to which workspace, and whether they are an admin. |
| `leads` | The leads, including a `triage` JSON column for readiness and SLA state. |
| `lead_events` | An audit trail: owner assigned, SLA breached, and so on. |
| `rulesets` | Per-workspace rules: thresholds, SLA minutes, routing mode, required fields. |
| `notifications` | In-app notifications, including SLA breaches. |
| `automations` | Webhook destinations and the trigger that fires each one. |
| `integration_connections`, `integration_secrets` | Connected services and their credentials, admin-only. |
| `sheet_imports` | Records of Google Sheets imports. |
| `workspace_wa_phones` | WhatsApp numbers registered to a workspace. |
| `access_requests` | Requests for access from the public site. |
| `feedback` | In-app feedback. |
| `demo_rate_limits` | Per-IP and per-user limits on demo creation. |

## Scheduled jobs

| Job | Schedule | What it does |
|---|---|---|
| `sla-scan-every-5-min` | every 5 minutes | Calls the `sla-scan` edge function through `pg_net`. |
| `cleanup-expired-demos` | hourly | Deletes demo workspaces past their expiry, with all their rows. |

## Demo workspaces

Visitors can try the product in a throwaway workspace. Each one is flagged `is_demo` with an expiry, creation is tracked per IP address and per user in a rate-limit table, and the hourly job removes expired workspaces together with their leads, events, rules, automations and memberships.

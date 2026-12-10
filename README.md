# KITE: a case study

KITE is a lead-operations platform. It takes inbound leads from forms, spreadsheets and messaging channels, works out how ready each one is, sends it to the right person, and tracks how fast anyone responds.

This repository documents how it is built and why. The application source is not in this repository. The live product is at [kitehq.app](https://www.kitehq.app).

## Try it

- **Sandbox demo:** [kitehq.app/interactive-demo?tour=spotlight](https://kitehq.app/interactive-demo?tour=spotlight) — a read‑only demo on sample data, no sign‑in required.
- **Spotlight tour:** the link automatically starts a 9‑step spotlight tour (inbox → scoring → routing → SLA) that dims the page and highlights one feature at a time. Replay it any time from **Restart Tour** in the demo banner.

## The problem

Inbound leads arrive messy and in several places: a web form, a spreadsheet export, a WhatsApp message. Two things go wrong. Leads that are ready to buy wait in a queue while a rep works through leads that were never going to convert. And nobody can say how long a lead sat before anyone touched it.

KITE puts every lead in one inbox, scores it, flags what is missing, assigns an owner, and raises an alert when a ready lead sits too long.

## Screenshots

> Lead names and company identifiers are blurred. These views use KITE's built‑in demo, which runs on synthetic data.

### Inbox — one accountable queue
![KITE inbox](assets/01-inbox.jpg)

Every inbound lead in one place, with score, qualification, readiness, confidence, owner and SLA status.

### A scored lead
![Scored lead detail](assets/02-scored-lead.jpg)

The opportunity brief, fit signals, lead snapshot and qualification summary — with the SLA clock on the right.

### Rules — thresholds and SLA
![Rules page](assets/03-rules.jpg)

Sales Ready and Nurture thresholds (70 / 45 by default) and the Sales Ready SLA window (30 minutes), configurable per workspace.

### SLA alert
![SLA breach notifications](assets/04-sla-alert.jpg)

When a Sales Ready lead sits past its SLA window, KITE logs a breach and raises a notification.

## How a lead moves through it

```mermaid
flowchart LR
    A["Web form webhook"] --> D[("Leads in Postgres")]
    B["Google Sheets import"] --> D
    C["WhatsApp message"] --> D
    D --> E["Score the lead"]
    E --> F{"Score against workspace thresholds"}
    F -->|Sales Ready| G["Fire automations"]
    F -->|Nurture| H["Stays in inbox"]
    F -->|Low Fit| H
    D --> I["Readiness check"]
    I -->|Missing info| J["Follow-up questions generated"]
    D --> K["Assign owner"]
    L["Scan every 5 minutes"] --> M{"Sales Ready and untouched past the SLA window"}
    M -->|Yes| N["Log breach, notify, fire automations"]
```

Scoring, readiness and routing are separate steps on purpose, covered below.

## Stack

| Layer | What it uses |
|---|---|
| Frontend | React, TypeScript, Vite, Tailwind, shadcn/ui |
| Backend | Supabase: Postgres, Auth, row-level security, edge functions |
| Scheduling | pg_cron calling an edge function through pg_net |
| Score orchestration | A Make.com scenario that returns the score |
| AI | OpenAI API, called from edge functions |
| Channels | HubSpot, Google Sheets, WhatsApp Cloud API, Slack, Zapier, n8n, Make |

More detail is in [docs/architecture.md](docs/architecture.md).

## Decisions worth explaining

**Thresholds are data, not code.** Each workspace stores its own Sales Ready and Nurture cut-offs, defaulting to 70 and 45. If someone saves an invalid set, such as a Nurture threshold at or above Sales Ready, the system falls back to the defaults instead of misrouting leads. Details in [docs/scoring.md](docs/scoring.md).

**Readiness is separate from the score.** A lead can score well and still be missing something a rep needs: a timeline, a budget, a decision maker. The readiness check looks for those with plain keyword lists, so the reason a lead is marked Needs Info is always readable. A person can override it.

**Routing is off by default.** The default mode is manual. Round robin is optional, and it keeps a cursor in the workspace's rules so assignment rotates fairly across restarts.

**The SLA scan is a scheduled job, not a request handler.** A cron job runs every five minutes. A lead is overdue when it is Sales Ready, not yet in discovery or closed, and untouched for longer than the workspace's SLA window (30 minutes by default). A breach is logged once and re-notified at most every 24 hours, so an alert means something.

**Tenant isolation lives in the database.** Tables are scoped to a workspace and protected by row-level security, and anything secret is readable only by workspace admins. See [docs/security-model.md](docs/security-model.md).

## Known gaps

I would rather list these than hide them.

- The numeric score comes from a Make.com scenario, not from code in the app. That makes it quick to change and hard to test, diff and version. Bringing the scoring logic into the repository, with tests, is the next structural change.
- `low_fit_threshold` is stored and editable, but the qualification function does not use it. Anything below the Nurture threshold is Low Fit.
- Round robin is the only routing mode.
- The in-app demo mode uses a random number generator in its simulated scoring. It is for demonstration only and is not the production path.

Measuring how well a router actually performs is a separate problem. I built a small open-source tool for it: [leadeval](https://github.com/tayloroliver0/leadeval).

## Repository

```
README.md
docs/
  architecture.md     components, edge functions, data model, scheduled jobs
  scoring.md          score to qualification, readiness, routing and SLA, with the exact defaults
  security-model.md   workspace isolation, admin-only secrets, webhook safety
  integrations.md     the services KITE talks to
  schema.sql          the 26 database migrations joined in order, with identifiers removed
assets/               product screenshots used in this README (identifiers blurred)
```

Built by Oliver Taylor. [LinkedIn](https://www.linkedin.com/in/oliver-taylor0)

# How KITE scores, qualifies, routes and times leads

Everything below is taken from the code. Where the code does not settle something, it says so.

## 1. Where the numeric score comes from

The `qualify-lead` edge function forwards a lead to an external Make.com webhook and returns what comes back: a final score, a deterministic score, an AI adjustment, role seniority, urgency, a short reasoning, and a confidence level.

**The weighting formula lives in that scenario, not in this repository.** The application consumes the score. It does not compute it. This is the main structural weakness of the current design and the first thing I would change (see the README).

## 2. Score to qualification

Defaults, per workspace and editable on the Rules page:

| Setting | Default |
|---|---|
| Sales Ready threshold | 70 |
| Nurture threshold | 45 |

```
score >= salesReady          -> Sales Ready
score >= nurture             -> Nurture
otherwise                    -> Low Fit
```

Guards:

- Each threshold is used only if it is a finite number from 0 to 100. Otherwise that field falls back to its default.
- If the Nurture threshold is not strictly lower than the Sales Ready threshold, the whole pair falls back to 70 and 45. A mis-saved rule cannot invert the funnel.
- If the score comes back empty or not a number, the lead is not scored and the user sees "Need more info to score this lead".

A `low_fit_threshold` setting (default 39) is stored, but the qualification function does not read it. Anything below the Nurture threshold is Low Fit.

## 3. After scoring

1. Readiness is computed (section 4).
2. If readiness is Needs Info and the lead is still New, its status becomes Needs Info.
3. If the lead is Sales Ready, the `sales_ready` automations fire.
4. If information is missing, follow-up questions are generated in the background.

## 4. Readiness

Readiness asks a different question from the score: can a rep act on this lead now? It looks for six things, and each one that is absent adds a plain-language label to the lead.

| Check | Label shown when it fails |
|---|---|
| Problem description is at least 120 characters | Detailed problem description |
| A timeline signal appears in the role, use case or description | Timeline / urgency |
| A business-impact signal appears | Business impact / ROI context |
| A decision-maker signal appears | Decision-maker involvement |
| Budget range is filled in | Budget range |
| Company size is filled in | Company size |

A lead with nothing missing is Ready. Otherwise it is Needs Info.

The signals are keyword lists. A few examples from each: timeline (`asap`, `this quarter`, `deadline`, `within`), impact (`revenue`, `cost`, `roi`, `bottleneck`, `manual`), decision maker (`ceo`, `director`, `head of`, `founder`, `owner`).

Keyword matching is crude, and I chose it knowing that. It is transparent: a rep can see exactly why a lead was flagged, and a person can override the result by marking a lead Ready or Needs Info by hand. The override wins.

## 5. Routing

Routing is off unless a workspace turns it on. The mode defaults to manual, and the only automatic mode is round robin.

```
eligible = the workspace's chosen owners, or all members if none are chosen
index    = routing_cursor mod number of eligible members
owner    = eligible[index]; then routing_cursor += 1
```

Each assignment writes an `owner_assigned` event, so there is an audit trail.

## 6. SLA

A scheduled job scans every five minutes. A lead is in breach when all three hold:

- it is Sales Ready
- its status is not Discovery Booked, Closed Lost or Closed Won
- its last activity is older than the workspace's SLA window (30 minutes by default)

On a breach the job records the time, adds a `sla_breached` event, creates a notification, and fires any enabled `sla_breach` automations. A lead that already breached in the last 24 hours is skipped, so one slow lead does not produce a stream of alerts.

## 7. Demo mode

The in-app demo uses a separate simulated scorer: a base of 30 plus points for company size, budget, seniority and a described use case, plus a small random component. It exists so a visitor can click around without a real scoring backend. It is not the production logic and its numbers should not be read as such.

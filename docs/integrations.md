# Integrations

Names only. No endpoints, tokens or customer configuration.

| Kind | Services |
|---|---|
| CRM | HubSpot |
| Webhook destinations | Make, Zapier, n8n, Slack |
| Data in and out | Google Sheets (OAuth), WhatsApp Cloud API |
| Services the backend calls | Supabase, Make.com (scoring), OpenAI, Resend (email), Google OAuth and Sheets APIs, Meta Graph API, Cloudflare Turnstile (bot protection) |

## Inbound paths

- A lead webhook endpoint for forms and other systems, protected by a per-workspace secret.
- A contact form on the public site.
- Google Sheets import, with a preview step before anything is written.
- WhatsApp messages, including voice notes that are transcribed.

## Outbound paths

- Automations fired on `sales_ready` and `sla_breach`.
- Rows appended to a connected Google Sheet.
- HubSpot is the only CRM in the interface today.

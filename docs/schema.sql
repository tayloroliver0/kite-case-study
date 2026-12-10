-- ============================================================
-- schema.sql — all Supabase migrations from supabase/migrations
-- joined in chronological (filename) order. Count: 26 files.
-- NOTE: the project identifier and one access token have been removed.
-- ============================================================


-- ========================================================
-- BEGIN 20260304145354_82a4dd4a-dcd9-4f90-a97e-266573ea2808.sql
-- ========================================================
ALTER TABLE public.leads ADD COLUMN IF NOT EXISTS triage jsonb DEFAULT NULL;
-- END 20260304145354_82a4dd4a-dcd9-4f90-a97e-266573ea2808.sql

-- ========================================================
-- BEGIN 20260304150124_9f90f263-9a42-4b3b-a3c8-9b432385c5d9.sql
-- ========================================================

-- Add ingest_secret column to workspaces
ALTER TABLE public.workspaces ADD COLUMN IF NOT EXISTS ingest_secret text DEFAULT NULL;

-- Allow workspace members to update their workspace (needed for rotate-ingest-secret)
CREATE POLICY "workspaces_update_by_membership" ON public.workspaces
FOR UPDATE TO authenticated
USING (EXISTS (
  SELECT 1 FROM memberships m
  WHERE m.workspace_id = workspaces.id AND m.user_id = auth.uid()
));

-- END 20260304150124_9f90f263-9a42-4b3b-a3c8-9b432385c5d9.sql

-- ========================================================
-- BEGIN 20260304154223_6b7881e9-b01f-43ec-92cd-d640e406ffa2.sql
-- ========================================================

CREATE TABLE public.notifications (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  workspace_id text NOT NULL,
  lead_id uuid REFERENCES public.leads(id) ON DELETE CASCADE,
  type text NOT NULL,
  title text NOT NULL,
  body text NOT NULL DEFAULT '',
  is_read boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;

CREATE POLICY "notifications_select_by_membership"
  ON public.notifications
  FOR SELECT
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM memberships m
      WHERE m.workspace_id = notifications.workspace_id
        AND m.user_id = auth.uid()
    )
  );

CREATE POLICY "notifications_insert_by_membership"
  ON public.notifications
  FOR INSERT
  TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM memberships m
      WHERE m.workspace_id = notifications.workspace_id
        AND m.user_id = auth.uid()
    )
  );

CREATE POLICY "notifications_update_by_membership"
  ON public.notifications
  FOR UPDATE
  TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM memberships m
      WHERE m.workspace_id = notifications.workspace_id
        AND m.user_id = auth.uid()
    )
  );

-- Also allow service role inserts (for edge function)
CREATE POLICY "notifications_insert_service"
  ON public.notifications
  FOR INSERT
  TO service_role
  WITH CHECK (true);

-- END 20260304154223_6b7881e9-b01f-43ec-92cd-d640e406ffa2.sql

-- ========================================================
-- BEGIN 20260304154515_94f13e9f-3997-4ff7-8078-2130b9d88fc6.sql
-- ========================================================

CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;

-- END 20260304154515_94f13e9f-3997-4ff7-8078-2130b9d88fc6.sql

-- ========================================================
-- BEGIN 20260304154547_2eec9977-96b6-4d35-b7c6-790c8472ab7e.sql
-- ========================================================

SELECT cron.schedule(
  'sla-scan-every-5-min',
  '*/5 * * * *',
  $$
  SELECT
    net.http_post(
      url := 'https://<project-ref>.supabase.co/functions/v1/sla-scan',
      headers := '{"Content-Type": "application/json", "Authorization": "Bearer <anon-key>"}'::jsonb,
      body := '{}'::jsonb
    ) AS request_id;
  $$
);

-- END 20260304154547_2eec9977-96b6-4d35-b7c6-790c8472ab7e.sql

-- ========================================================
-- BEGIN 20260304155019_a8dd1e51-c7d1-4f02-9fcc-846a08edd3a6.sql
-- ========================================================
ALTER TABLE public.leads ADD COLUMN first_touch_at timestamptz;
-- END 20260304155019_a8dd1e51-c7d1-4f02-9fcc-846a08edd3a6.sql

-- ========================================================
-- BEGIN 20260304160858_ec63b81a-93db-4623-931c-7b21ca6e619d.sql
-- ========================================================

-- Create automations table
CREATE TABLE public.automations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  workspace_id text NOT NULL,
  trigger text NOT NULL,
  webhook_url text NOT NULL,
  secret_header_name text DEFAULT 'X-IntakeOps-Secret',
  secret_value text,
  enabled boolean DEFAULT true,
  last_fired_at timestamptz,
  last_status_code int,
  created_at timestamptz DEFAULT now()
);

-- Enable RLS
ALTER TABLE public.automations ENABLE ROW LEVEL SECURITY;

-- Helper function: check if user is admin of workspace
CREATE OR REPLACE FUNCTION public.is_workspace_admin(_workspace_id text, _user_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.memberships
    WHERE workspace_id = _workspace_id
      AND user_id = _user_id
      AND role = 'admin'
  )
$$;

-- Select: any workspace member
CREATE POLICY "automations_select_by_membership"
ON public.automations FOR SELECT TO authenticated
USING (EXISTS (
  SELECT 1 FROM memberships m
  WHERE m.workspace_id = automations.workspace_id AND m.user_id = auth.uid()
));

-- Insert: admin only
CREATE POLICY "automations_insert_admin"
ON public.automations FOR INSERT TO authenticated
WITH CHECK (public.is_workspace_admin(automations.workspace_id, auth.uid()));

-- Update: admin only
CREATE POLICY "automations_update_admin"
ON public.automations FOR UPDATE TO authenticated
USING (public.is_workspace_admin(automations.workspace_id, auth.uid()));

-- Delete: admin only
CREATE POLICY "automations_delete_admin"
ON public.automations FOR DELETE TO authenticated
USING (public.is_workspace_admin(automations.workspace_id, auth.uid()));

-- END 20260304160858_ec63b81a-93db-4623-931c-7b21ca6e619d.sql

-- ========================================================
-- BEGIN 20260306151956_ca18a7b3-8e55-4dc0-bc6b-475fa2caae36.sql
-- ========================================================

-- Allow workspace members to see other members in the same workspace
CREATE POLICY "memberships_select_by_workspace" ON public.memberships
FOR SELECT TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.memberships m
    WHERE m.workspace_id = memberships.workspace_id
      AND m.user_id = auth.uid()
  )
);

-- Allow admins to insert new members (for invite acceptance via edge fn uses service role, but also for direct admin adds)
CREATE POLICY "memberships_insert_admin" ON public.memberships
FOR INSERT TO authenticated
WITH CHECK (
  public.is_workspace_admin(workspace_id, auth.uid())
);

-- Allow admins to update member roles
CREATE POLICY "memberships_update_admin" ON public.memberships
FOR UPDATE TO authenticated
USING (
  public.is_workspace_admin(workspace_id, auth.uid())
);

-- Allow admins to remove members
CREATE POLICY "memberships_delete_admin" ON public.memberships
FOR DELETE TO authenticated
USING (
  public.is_workspace_admin(workspace_id, auth.uid())
);

-- END 20260306151956_ca18a7b3-8e55-4dc0-bc6b-475fa2caae36.sql

-- ========================================================
-- BEGIN 20260306162753_c207e6b3-aea8-4093-a0c4-042bf082d469.sql
-- ========================================================
-- Allow workspace admins to delete leads
CREATE POLICY "leads_delete_by_admin"
ON public.leads
FOR DELETE
TO authenticated
USING (
  is_workspace_admin(workspace_id, auth.uid())
);

-- Allow workspace admins to delete lead_events
CREATE POLICY "lead_events_delete_by_admin"
ON public.lead_events
FOR DELETE
TO authenticated
USING (
  is_workspace_admin(workspace_id, auth.uid())
);

-- Allow workspace admins to delete notifications
CREATE POLICY "notifications_delete_by_admin"
ON public.notifications
FOR DELETE
TO authenticated
USING (
  is_workspace_admin(workspace_id, auth.uid())
);
-- END 20260306162753_c207e6b3-aea8-4093-a0c4-042bf082d469.sql

-- ========================================================
-- BEGIN 20260306162951_47159728-eb09-4521-ba69-7221ca854b51.sql
-- ========================================================
-- Make user_id NOT NULL
ALTER TABLE public.feedback ALTER COLUMN user_id SET NOT NULL;

-- Drop old insert policy missing user_id check
DROP POLICY IF EXISTS "feedback_insert_by_membership" ON public.feedback;

-- Recreate with user_id = auth.uid() check
CREATE POLICY "feedback_insert_by_membership"
ON public.feedback
FOR INSERT
TO authenticated
WITH CHECK (
  user_id = auth.uid()
  AND EXISTS (
    SELECT 1 FROM public.memberships m
    WHERE m.workspace_id = feedback.workspace_id
      AND m.user_id = auth.uid()
  )
);

-- Allow users to see their own feedback
CREATE POLICY "feedback_select_own"
ON public.feedback
FOR SELECT
TO authenticated
USING (user_id = auth.uid());
-- END 20260306162951_47159728-eb09-4521-ba69-7221ca854b51.sql

-- ========================================================
-- BEGIN 20260311172019_a4bb0c2d-af19-49d9-a991-4a678238e0e3.sql
-- ========================================================
DROP POLICY "workspaces_update_by_membership" ON public.workspaces;
CREATE POLICY "workspaces_update_admin_only" ON public.workspaces
FOR UPDATE TO authenticated
USING (public.is_workspace_admin(id, auth.uid()))
WITH CHECK (public.is_workspace_admin(id, auth.uid()));
-- END 20260311172019_a4bb0c2d-af19-49d9-a991-4a678238e0e3.sql

-- ========================================================
-- BEGIN 20260311174912_f20f8e2d-36cf-4b40-a663-b4f3b2d5b8fe.sql
-- ========================================================

CREATE OR REPLACE VIEW public.integration_connections_safe AS
SELECT
  id,
  workspace_id,
  type,
  enabled,
  jsonb_build_object(
    'spreadsheet_id', config->'spreadsheet_id',
    'spreadsheet_url', config->'spreadsheet_url',
    'connected_by', config->'connected_by'
  ) AS config,
  last_error,
  last_fired_at,
  last_status_code,
  created_at
FROM public.integration_connections;

-- END 20260311174912_f20f8e2d-36cf-4b40-a663-b4f3b2d5b8fe.sql

-- ========================================================
-- BEGIN 20260311174930_d42ff6a9-92c6-4ce5-8efc-4da9e442a20d.sql
-- ========================================================

DROP VIEW IF EXISTS public.integration_connections_safe;

CREATE VIEW public.integration_connections_safe
WITH (security_invoker = true)
AS
SELECT
  id,
  workspace_id,
  type,
  enabled,
  jsonb_build_object(
    'spreadsheet_id', config->'spreadsheet_id',
    'spreadsheet_url', config->'spreadsheet_url',
    'connected_by', config->'connected_by'
  ) AS config,
  last_error,
  last_fired_at,
  last_status_code,
  created_at
FROM public.integration_connections;

-- END 20260311174930_d42ff6a9-92c6-4ce5-8efc-4da9e442a20d.sql

-- ========================================================
-- BEGIN 20260312115316_6de970b8-86fc-4306-891d-f734ea38d5b1.sql
-- ========================================================
-- Create a safe view for automations that masks secret columns for non-admins
CREATE OR REPLACE VIEW public.automations_safe
WITH (security_invoker = true)
AS
SELECT
  id,
  workspace_id,
  trigger,
  webhook_url,
  CASE
    WHEN public.is_workspace_admin(workspace_id, auth.uid()) THEN secret_header_name
    ELSE NULL
  END AS secret_header_name,
  CASE
    WHEN public.is_workspace_admin(workspace_id, auth.uid()) THEN secret_value
    ELSE NULL
  END AS secret_value,
  enabled,
  last_fired_at,
  last_status_code,
  created_at
FROM public.automations;

-- Also restrict the base table SELECT to admin-only
DROP POLICY IF EXISTS "automations_select_by_membership" ON public.automations;
CREATE POLICY "automations_select_admin_only"
ON public.automations FOR SELECT TO authenticated
USING (public.is_workspace_admin(workspace_id, auth.uid()));
-- END 20260312115316_6de970b8-86fc-4306-891d-f734ea38d5b1.sql

-- ========================================================
-- BEGIN 20260318113758_80aedcac-4dde-4551-bbd6-279738b546a4.sql
-- ========================================================

-- Add is_demo and expires_at columns to workspaces
ALTER TABLE public.workspaces
  ADD COLUMN IF NOT EXISTS is_demo boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS expires_at timestamp with time zone;

-- Create a cleanup function for expired demo workspaces
CREATE OR REPLACE FUNCTION public.cleanup_expired_demos()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  ws_id text;
BEGIN
  FOR ws_id IN
    SELECT id FROM public.workspaces
    WHERE is_demo = true AND expires_at < now()
  LOOP
    DELETE FROM public.notifications WHERE workspace_id = ws_id;
    DELETE FROM public.lead_events WHERE workspace_id = ws_id;
    DELETE FROM public.leads WHERE workspace_id = ws_id;
    DELETE FROM public.rulesets WHERE workspace_id = ws_id;
    DELETE FROM public.automations WHERE workspace_id = ws_id;
    DELETE FROM public.sheet_imports WHERE workspace_id = ws_id;
    DELETE FROM public.feedback WHERE workspace_id = ws_id;
    DELETE FROM public.memberships WHERE workspace_id = ws_id;
    DELETE FROM public.workspaces WHERE id = ws_id;
  END LOOP;
END;
$$;

-- END 20260318113758_80aedcac-4dde-4551-bbd6-279738b546a4.sql

-- ========================================================
-- BEGIN 20260318114144_d8d9ff1b-2215-4504-b563-5845ca107c0b.sql
-- ========================================================

-- Enable pg_cron and pg_net extensions
CREATE EXTENSION IF NOT EXISTS pg_cron WITH SCHEMA pg_catalog;
CREATE EXTENSION IF NOT EXISTS pg_net WITH SCHEMA extensions;

-- END 20260318114144_d8d9ff1b-2215-4504-b563-5845ca107c0b.sql

-- ========================================================
-- BEGIN 20260318114204_4edac8ea-ee02-4b6e-a363-088c69a49b5c.sql
-- ========================================================

SELECT cron.schedule(
  'cleanup-expired-demos',
  '0 * * * *',
  'SELECT public.cleanup_expired_demos();'
);

-- END 20260318114204_4edac8ea-ee02-4b6e-a363-088c69a49b5c.sql

-- ========================================================
-- BEGIN 20260318125753_68dcfc7b-fbda-4d74-b528-c981cf1f8c57.sql
-- ========================================================
CREATE TABLE public.demo_rate_limits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  ip_address text NOT NULL,
  user_id uuid,
  created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_demo_rate_limits_ip ON public.demo_rate_limits (ip_address, created_at);
CREATE INDEX idx_demo_rate_limits_user ON public.demo_rate_limits (user_id, created_at);

ALTER TABLE public.demo_rate_limits ENABLE ROW LEVEL SECURITY;
-- END 20260318125753_68dcfc7b-fbda-4d74-b528-c981cf1f8c57.sql

-- ========================================================
-- BEGIN 20260323102426_2185db83-c304-4827-9809-165259b28618.sql
-- ========================================================
-- Add RLS policies to integration_secrets table (admin-only access via workspace membership)
CREATE POLICY "integration_secrets_select_admin"
ON public.integration_secrets
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.integration_connections ic
    JOIN public.memberships m ON m.workspace_id = ic.workspace_id
    WHERE ic.id = integration_secrets.connection_id
      AND m.user_id = auth.uid()
      AND m.role = 'admin'
  )
);

CREATE POLICY "integration_secrets_insert_admin"
ON public.integration_secrets
FOR INSERT
TO authenticated
WITH CHECK (
  EXISTS (
    SELECT 1 FROM public.integration_connections ic
    JOIN public.memberships m ON m.workspace_id = ic.workspace_id
    WHERE ic.id = integration_secrets.connection_id
      AND m.user_id = auth.uid()
      AND m.role = 'admin'
  )
);

CREATE POLICY "integration_secrets_update_admin"
ON public.integration_secrets
FOR UPDATE
TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.integration_connections ic
    JOIN public.memberships m ON m.workspace_id = ic.workspace_id
    WHERE ic.id = integration_secrets.connection_id
      AND m.user_id = auth.uid()
      AND m.role = 'admin'
  )
);

CREATE POLICY "integration_secrets_delete_admin"
ON public.integration_secrets
FOR DELETE
TO authenticated
USING (
  EXISTS (
    SELECT 1 FROM public.integration_connections ic
    JOIN public.memberships m ON m.workspace_id = ic.workspace_id
    WHERE ic.id = integration_secrets.connection_id
      AND m.user_id = auth.uid()
      AND m.role = 'admin'
  )
);

-- Also allow service_role full access (for edge functions)
CREATE POLICY "integration_secrets_service_role"
ON public.integration_secrets
FOR ALL
TO service_role
USING (true)
WITH CHECK (true);
-- END 20260323102426_2185db83-c304-4827-9809-165259b28618.sql

-- ========================================================
-- BEGIN 20260323104307_317af135-8e4a-4dd7-b65c-ab000b8bc3be.sql
-- ========================================================
-- Create a security barrier view that excludes ingest_secret for non-admin members
CREATE OR REPLACE VIEW public.workspaces_member
WITH (security_barrier = true) AS
SELECT id, name, is_demo, expires_at, created_at
FROM public.workspaces;
-- END 20260323104307_317af135-8e4a-4dd7-b65c-ab000b8bc3be.sql

-- ========================================================
-- BEGIN 20260323105032_43bbb077-97b2-4381-8a40-67fe294b914d.sql
-- ========================================================

-- Fix 1: Recreate workspaces_member view with SECURITY INVOKER (fixes security_definer_view lint)
DROP VIEW IF EXISTS public.workspaces_member;
CREATE VIEW public.workspaces_member
WITH (security_invoker = true) AS
SELECT id, name, is_demo, expires_at, created_at
FROM public.workspaces;

-- Fix 2: Create admin-only RPC to fetch ingest_secret (so we can revoke column access)
CREATE OR REPLACE FUNCTION public.get_ingest_secret(_workspace_id text)
RETURNS text
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT w.ingest_secret
  FROM public.workspaces w
  WHERE w.id = _workspace_id
    AND EXISTS (
      SELECT 1 FROM public.memberships m
      WHERE m.workspace_id = _workspace_id
        AND m.user_id = auth.uid()
        AND m.role = 'admin'
    );
$$;

-- Fix 3: Revoke direct SELECT on ingest_secret column from non-service roles
REVOKE SELECT (ingest_secret) ON public.workspaces FROM authenticated;
REVOKE SELECT (ingest_secret) ON public.workspaces FROM anon;

-- END 20260323105032_43bbb077-97b2-4381-8a40-67fe294b914d.sql

-- ========================================================
-- BEGIN 20260326105011_8fdb2e87-41be-42e8-8f55-408e47cf3002.sql
-- ========================================================

-- Recreate the view as security_invoker so RLS on the underlying automations table applies
DROP VIEW IF EXISTS public.automations_safe;

CREATE VIEW public.automations_safe
WITH (security_invoker = true)
AS
SELECT
  id,
  workspace_id,
  trigger,
  webhook_url,
  CASE
    WHEN is_workspace_admin(workspace_id, auth.uid()) THEN secret_header_name
    ELSE NULL::text
  END AS secret_header_name,
  CASE
    WHEN is_workspace_admin(workspace_id, auth.uid()) THEN secret_value
    ELSE NULL::text
  END AS secret_value,
  enabled,
  last_fired_at,
  last_status_code,
  created_at
FROM public.automations;

-- END 20260326105011_8fdb2e87-41be-42e8-8f55-408e47cf3002.sql

-- ========================================================
-- BEGIN 20260328083910_e8851cfa-7ff5-4988-8709-11226c994314.sql
-- ========================================================
-- Recreate automations_safe view WITHOUT secret_value column
DROP VIEW IF EXISTS public.automations_safe;

CREATE VIEW public.automations_safe
  WITH (security_invoker = true)
AS
SELECT
  id,
  workspace_id,
  trigger,
  webhook_url,
  CASE
    WHEN is_workspace_admin(workspace_id, auth.uid()) THEN secret_header_name
    ELSE NULL::text
  END AS secret_header_name,
  enabled,
  last_fired_at,
  last_status_code,
  created_at
FROM public.automations;
-- END 20260328083910_e8851cfa-7ff5-4988-8709-11226c994314.sql

-- ========================================================
-- BEGIN 20260401100000_workspace_wa_phones.sql
-- ========================================================
-- workspace_wa_phones
-- Maps a KITE client's WhatsApp Business phone number to their workspace.
-- Used by kite-wa-inbound to route forwarded messages to the correct workspace.
-- workspaces.id is type TEXT — confirmed from schema.

CREATE TABLE public.workspace_wa_phones (
  id            uuid        PRIMARY KEY DEFAULT gen_random_uuid(),
  workspace_id  text        NOT NULL REFERENCES public.workspaces(id) ON DELETE CASCADE,
  phone_e164    text        NOT NULL,   -- E.164 format, e.g. "+15551234567"
  label         text,                  -- optional human label: "Main line", "Sales"
  registered_by uuid,                  -- auth.uid() of the admin who registered it
  registered_at timestamptz NOT NULL DEFAULT now(),
  is_active     boolean     NOT NULL DEFAULT true,
  CONSTRAINT uq_wa_phone UNIQUE (phone_e164)
);

CREATE INDEX idx_wa_phones_workspace ON public.workspace_wa_phones (workspace_id);

ALTER TABLE public.workspace_wa_phones ENABLE ROW LEVEL SECURITY;

-- Workspace members can view their own workspace's registered phones
CREATE POLICY "wa_phones_select_member"
ON public.workspace_wa_phones FOR SELECT TO authenticated
USING (public.is_workspace_member(workspace_id));

-- Workspace admins can insert/update/delete
CREATE POLICY "wa_phones_write_admin"
ON public.workspace_wa_phones FOR ALL TO authenticated
USING   (public.is_workspace_admin(workspace_id))
WITH CHECK (public.is_workspace_admin(workspace_id));

-- Service role (edge functions) can read all rows for routing
CREATE POLICY "wa_phones_service_role"
ON public.workspace_wa_phones FOR ALL TO service_role
USING (true) WITH CHECK (true);

-- ─── register_wa_phone ─────────────────────────────────────────────────────
-- SECURITY DEFINER RPC so the frontend can write without exposing service role.
-- Uses the two-arg is_workspace_admin to verify caller is an admin.
-- Upserts: re-registers a previously deactivated phone without error.

CREATE OR REPLACE FUNCTION public.register_wa_phone(
  _workspace_id text,
  _phone_e164   text,
  _label        text DEFAULT NULL
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  _new_id uuid;
BEGIN
  IF NOT public.is_workspace_admin(_workspace_id, auth.uid()) THEN
    RETURN json_build_object('success', false, 'error', 'admin_required');
  END IF;

  INSERT INTO public.workspace_wa_phones (workspace_id, phone_e164, label, registered_by, is_active)
  VALUES (_workspace_id, _phone_e164, _label, auth.uid(), true)
  ON CONFLICT (phone_e164) DO UPDATE
    SET is_active       = true,
        label           = EXCLUDED.label,
        registered_by   = EXCLUDED.registered_by,
        registered_at   = now(),
        workspace_id    = EXCLUDED.workspace_id
  RETURNING id INTO _new_id;

  RETURN json_build_object('success', true, 'id', _new_id);
END;
$$;

-- ─── deregister_wa_phone ───────────────────────────────────────────────────
-- Soft-deletes (is_active = false) so audit trail is preserved.

CREATE OR REPLACE FUNCTION public.deregister_wa_phone(
  _workspace_id text,
  _phone_id     uuid
)
RETURNS json
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT public.is_workspace_admin(_workspace_id, auth.uid()) THEN
    RETURN json_build_object('success', false, 'error', 'admin_required');
  END IF;

  UPDATE public.workspace_wa_phones
  SET is_active = false
  WHERE id = _phone_id AND workspace_id = _workspace_id;

  RETURN json_build_object('success', true);
END;
$$;

-- END 20260401100000_workspace_wa_phones.sql

-- ========================================================
-- BEGIN 20260402100000_voice_note_storage_bucket.sql
-- ========================================================
-- Private bucket for manually uploaded WhatsApp voice notes.
-- Edge functions access via service role (bypasses RLS).
-- No public access. 6 MB file size cap matches edge function body limit.
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'voice-notes',
  'voice-notes',
  false,
  6291456,   -- 6 MB
  ARRAY['audio/ogg','audio/mpeg','audio/mp4','audio/m4a','audio/wav','audio/webm','audio/x-m4a','audio/x-wav']
)
ON CONFLICT (id) DO NOTHING;

-- END 20260402100000_voice_note_storage_bucket.sql

-- ========================================================
-- BEGIN 20260403110000_access_requests.sql
-- ========================================================
-- Access requests table: stores early-access form submissions for manual review.
-- Status lifecycle: pending → approved | waitlisted | rejected
-- Approval workflow: admin updates status in Supabase dashboard, then sends
-- the approved user a magic link via Authentication → Users → Invite user.

create table if not exists access_requests (
  id                    uuid primary key default gen_random_uuid(),
  full_name             text not null,
  business_name         text not null,
  work_email            text not null,
  website_or_ig         text,
  business_type         text,
  team_size             text,
  country_timezone      text,
  inbound_channels      text[],
  uses_whatsapp_biz     boolean,
  inbound_per_week      text,
  voice_notes_common    text,            -- "yes" | "no" | "sometimes"
  biggest_problem       text,
  why_kite_now          text,
  status                text not null default 'pending',
  submitted_at          timestamptz not null default now(),
  reviewed_at           timestamptz,
  reviewer_notes        text
);

-- No public RLS policies — all access goes through the service role (edge functions).
-- The table is private by default.
alter table access_requests enable row level security;

-- Index for the approval check performed by bootstrap-workspace.
create index if not exists access_requests_email_status
  on access_requests (work_email, status);

-- END 20260403110000_access_requests.sql

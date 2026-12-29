-- Central platform controls and tamper-resistant administrator audit trail.
-- Additive migration: preserves all existing application data.

create table public.platform_settings (
  singleton boolean primary key default true check (singleton is true),
  maintenance_mode boolean not null default false,
  maintenance_message text not null default 'SpeciSite is temporarily under maintenance. Please try again later.',
  maintenance_until timestamptz,
  read_only_mode boolean not null default false,
  registrations_enabled boolean not null default true,
  site_creation_enabled boolean not null default true,
  publishing_enabled boolean not null default true,
  uploads_enabled boolean not null default true,
  ai_enabled boolean not null default false,
  payments_enabled boolean not null default false,
  updated_by uuid references auth.users(id) on delete set null,
  updated_at timestamptz not null default now(),
  constraint platform_settings_message_length
    check (char_length(btrim(maintenance_message)) between 1 and 500)
);

comment on table public.platform_settings is
  'Singleton operational controls for SpeciSite. Client writes are restricted to the registered administrator.';
comment on column public.platform_settings.read_only_mode is
  'Global write freeze switch. Application services must enforce this before mutating user data.';
comment on column public.platform_settings.payments_enabled is
  'Global payment kill switch. Defaults off until a compliant payment provider is configured.';
comment on column public.platform_settings.ai_enabled is
  'Global AI feature switch. Defaults off until an AI provider and usage controls are configured.';

insert into public.platform_settings (singleton)
values (true)
on conflict (singleton) do nothing;

create table public.admin_audit_log (
  id bigint generated always as identity primary key,
  actor_user_id uuid references auth.users(id) on delete set null,
  action text not null
    check (action ~ '^[a-z][a-z0-9._-]{1,95}$'),
  target_type text not null
    check (target_type ~ '^[a-z][a-z0-9._-]{1,63}$'),
  target_id text,
  metadata jsonb not null default '{}'::jsonb
    check (jsonb_typeof(metadata) = 'object' and octet_length(metadata::text) <= 16384),
  request_id uuid,
  created_at timestamptz not null default now()
);

comment on table public.admin_audit_log is
  'Append-only audit records for privileged SpeciSite operations. No client-side insert, update, or delete access.';
comment on column public.admin_audit_log.metadata is
  'Small structured metadata only. Never store passwords, access tokens, secret keys, or payment credentials here.';

create index admin_audit_log_created_at_idx
  on public.admin_audit_log (created_at desc);
create index admin_audit_log_actor_created_at_idx
  on public.admin_audit_log (actor_user_id, created_at desc)
  where actor_user_id is not null;
create index admin_audit_log_target_idx
  on public.admin_audit_log (target_type, target_id, created_at desc);

alter table public.platform_settings enable row level security;
alter table public.admin_audit_log enable row level security;

-- Remove default Data API grants, then grant only the needed columns/actions.
revoke all on table public.platform_settings from anon, authenticated;
grant select (
  maintenance_mode, maintenance_message, maintenance_until, read_only_mode,
  registrations_enabled, site_creation_enabled, publishing_enabled,
  uploads_enabled, ai_enabled, payments_enabled, updated_at
) on public.platform_settings to anon, authenticated;
grant update (
  maintenance_mode, maintenance_message, maintenance_until, read_only_mode,
  registrations_enabled, site_creation_enabled, publishing_enabled,
  uploads_enabled, ai_enabled, payments_enabled
) on public.platform_settings to authenticated;

create policy "Platform status is readable"
  on public.platform_settings
  for select
  to anon, authenticated
  using (true);

create policy "Only the registered administrator can update platform controls"
  on public.platform_settings
  for update
  to authenticated
  using (
    exists (
      select 1
      from public.site_admins a
      where a.user_id = (select auth.uid())
    )
  )
  with check (
    exists (
      select 1
      from public.site_admins a
      where a.user_id = (select auth.uid())
    )
  );

-- Expose a narrow, invoker-security view for the public maintenance/status screen.
create view public.platform_public_status
with (security_invoker = true)
as
select
  maintenance_mode,
  maintenance_message,
  maintenance_until,
  read_only_mode,
  registrations_enabled,
  site_creation_enabled,
  publishing_enabled,
  uploads_enabled,
  ai_enabled,
  payments_enabled,
  updated_at
from public.platform_settings
where singleton = true;

grant select on public.platform_public_status to anon, authenticated;

revoke all on table public.admin_audit_log from anon, authenticated, service_role;
grant select on table public.admin_audit_log to authenticated;

create policy "Only the registered administrator can read audit records"
  on public.admin_audit_log
  for select
  to authenticated
  using (
    exists (
      select 1
      from public.site_admins a
      where a.user_id = (select auth.uid())
    )
  );

-- Force server-derived audit identity and timestamps; clients cannot set these columns.
create or replace function private.touch_platform_settings()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  new.updated_at := pg_catalog.now();
  new.updated_by := auth.uid();
  return new;
end;
$function$;

revoke all on function private.touch_platform_settings() from public, anon, authenticated;

create trigger platform_settings_touch_updated_at
before update on public.platform_settings
for each row
execute function private.touch_platform_settings();

-- The audit trigger is SECURITY DEFINER only because end-user clients have no
-- INSERT privilege on the append-only audit table. It accepts no caller-supplied
-- actor identity and records only field names / non-sensitive page metadata.
create or replace function private.audit_platform_settings_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  changed_fields text[] := array[]::text[];
begin
  if tg_op = 'UPDATE' then
    if old.maintenance_mode is distinct from new.maintenance_mode then changed_fields := array_append(changed_fields, 'maintenance_mode'); end if;
    if old.maintenance_message is distinct from new.maintenance_message then changed_fields := array_append(changed_fields, 'maintenance_message'); end if;
    if old.maintenance_until is distinct from new.maintenance_until then changed_fields := array_append(changed_fields, 'maintenance_until'); end if;
    if old.read_only_mode is distinct from new.read_only_mode then changed_fields := array_append(changed_fields, 'read_only_mode'); end if;
    if old.registrations_enabled is distinct from new.registrations_enabled then changed_fields := array_append(changed_fields, 'registrations_enabled'); end if;
    if old.site_creation_enabled is distinct from new.site_creation_enabled then changed_fields := array_append(changed_fields, 'site_creation_enabled'); end if;
    if old.publishing_enabled is distinct from new.publishing_enabled then changed_fields := array_append(changed_fields, 'publishing_enabled'); end if;
    if old.uploads_enabled is distinct from new.uploads_enabled then changed_fields := array_append(changed_fields, 'uploads_enabled'); end if;
    if old.ai_enabled is distinct from new.ai_enabled then changed_fields := array_append(changed_fields, 'ai_enabled'); end if;
    if old.payments_enabled is distinct from new.payments_enabled then changed_fields := array_append(changed_fields, 'payments_enabled'); end if;

    if cardinality(changed_fields) > 0 then
      insert into public.admin_audit_log (
        actor_user_id, action, target_type, target_id, metadata
      )
      values (
        new.updated_by,
        'platform.settings.updated',
        'platform_settings',
        'singleton',
        pg_catalog.jsonb_build_object('changed_fields', changed_fields)
      );
    end if;
  end if;
  return new;
end;
$function$;

revoke all on function private.audit_platform_settings_change() from public, anon, authenticated;

create trigger platform_settings_audit_changes
after update on public.platform_settings
for each row
execute function private.audit_platform_settings_change();

create or replace function private.audit_site_page_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  actor uuid := auth.uid();
  event_action text;
  page_id text;
  page_slug text;
  page_title text;
  page_version integer;
begin
  if tg_op = 'INSERT' then
    event_action := 'platform.page.created';
    page_id := new.id::text;
    page_slug := new.slug;
    page_title := new.title;
    page_version := new.version;
  elsif tg_op = 'UPDATE' then
    if old.slug is not distinct from new.slug
       and old.title is not distinct from new.title
       and old.file_path is not distinct from new.file_path
       and old.html_content is not distinct from new.html_content
       and old.is_published is not distinct from new.is_published
       and old.requires_auth is not distinct from new.requires_auth then
      return new;
    end if;
    event_action := 'platform.page.updated';
    page_id := new.id::text;
    page_slug := new.slug;
    page_title := new.title;
    page_version := new.version;
  elsif tg_op = 'DELETE' then
    event_action := 'platform.page.deleted';
    page_id := old.id::text;
    page_slug := old.slug;
    page_title := old.title;
    page_version := old.version;
  end if;

  insert into public.admin_audit_log (
    actor_user_id, action, target_type, target_id, metadata
  )
  values (
    actor,
    event_action,
    'platform_page',
    page_id,
    pg_catalog.jsonb_build_object(
      'slug', page_slug,
      'title', page_title,
      'version', page_version
    )
  );

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$function$;

revoke all on function private.audit_site_page_change() from public, anon, authenticated;

create trigger site_pages_audit_changes
after insert or update or delete on public.site_pages
for each row
execute function private.audit_site_page_change();

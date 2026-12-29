-- Smoke tests for the SpeciSite platform controls and audit log.
-- Run with a database role that can inspect PostgreSQL catalogs.

begin;

do $$
begin
  if not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'platform_settings'
      and c.relrowsecurity
  ) then
    raise exception 'platform_settings must have RLS enabled';
  end if;

  if not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public'
      and c.relname = 'admin_audit_log'
      and c.relrowsecurity
  ) then
    raise exception 'admin_audit_log must have RLS enabled';
  end if;

  if has_table_privilege('anon', 'public.platform_settings', 'INSERT,UPDATE,DELETE') then
    raise exception 'anon must not mutate platform_settings';
  end if;

  if has_table_privilege('authenticated', 'public.platform_settings', 'INSERT,DELETE') then
    raise exception 'authenticated must not insert or delete platform_settings';
  end if;

  if has_table_privilege('authenticated', 'public.admin_audit_log', 'INSERT,UPDATE,DELETE') then
    raise exception 'authenticated must not mutate admin_audit_log';
  end if;

  if has_table_privilege('service_role', 'public.admin_audit_log', 'UPDATE,DELETE,TRUNCATE') then
    raise exception 'service_role must not rewrite or delete admin_audit_log';
  end if;

  if not has_column_privilege('authenticated', 'public.platform_settings', 'maintenance_mode', 'UPDATE') then
    raise exception 'authenticated role needs column UPDATE grant; RLS restricts it to the administrator';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'platform_settings'
      and cmd = 'UPDATE'
      and roles @> array['authenticated']::name[]
  ) then
    raise exception 'platform_settings must have an authenticated UPDATE policy';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'admin_audit_log'
      and cmd = 'SELECT'
      and roles @> array['authenticated']::name[]
  ) then
    raise exception 'admin_audit_log must have an administrator-only SELECT policy';
  end if;

  if not exists (
    select 1 from public.platform_public_status
  ) then
    raise exception 'platform_public_status must return its singleton row';
  end if;

  if exists (
    select 1 from pg_constraint
    where conrelid = 'public.admin_audit_log'::regclass
      and conname = 'admin_audit_log_actor_user_id_fkey'
  ) then
    raise exception 'audit actor IDs must remain historical when an auth user is deleted';
  end if;

  if not exists (
    select 1 from pg_trigger
    where tgname = 'site_profiles_enforce_platform_read_only'
      and not tgisinternal
  ) then
    raise exception 'site_profiles must enforce platform read-only mode';
  end if;

  if not exists (
    select 1 from pg_trigger
    where tgname = 'site_pages_enforce_platform_read_only'
      and not tgisinternal
  ) then
    raise exception 'site_pages must enforce platform read-only mode';
  end if;

  if not exists (
    select 1 from pg_trigger
    where tgname = 'auth_users_guard_platform_registration'
      and not tgisinternal
  ) then
    raise exception 'auth.users must enforce the registration kill switch';
  end if;

  if not exists (
    select 1 from pg_trigger
    where tgname = 'site_payments_guard_platform_toggle'
      and not tgisinternal
  ) then
    raise exception 'site_payments must enforce the payment kill switch';
  end if;

  if exists (
    select 1 from public.platform_settings
    where site_creation_enabled
       or publishing_enabled
       or uploads_enabled
       or ai_enabled
       or payments_enabled
  ) then
    raise exception 'Unimplemented features must remain disabled until backend enforcement is deployed';
  end if;
end;
$$;

rollback;

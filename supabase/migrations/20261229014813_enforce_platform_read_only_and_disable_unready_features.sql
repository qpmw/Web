-- Enforce the global read-only switch at the database boundary.
-- Features without a complete server-side implementation remain disabled.

update public.platform_settings
set
  site_creation_enabled = false,
  publishing_enabled = false,
  uploads_enabled = false,
  ai_enabled = false,
  payments_enabled = false
where singleton = true;

create or replace function private.enforce_platform_read_only()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  is_read_only boolean;
begin
  select ps.read_only_mode
    into is_read_only
  from public.platform_settings ps
  where ps.singleton = true;

  if coalesce(is_read_only, false) then
    raise exception using
      errcode = 'P0001',
      message = 'SPECISITE_READ_ONLY',
      detail = 'Writes are temporarily disabled by the platform administrator.';
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$function$;

revoke all on function private.enforce_platform_read_only() from public, anon, authenticated;

drop trigger if exists site_pages_enforce_platform_read_only on public.site_pages;
create trigger site_pages_enforce_platform_read_only
before insert or update or delete on public.site_pages
for each row execute function private.enforce_platform_read_only();

drop trigger if exists site_profiles_enforce_platform_read_only on public.site_profiles;
create trigger site_profiles_enforce_platform_read_only
before insert or update or delete on public.site_profiles
for each row execute function private.enforce_platform_read_only();

drop trigger if exists site_payments_enforce_platform_read_only on public.site_payments;
create trigger site_payments_enforce_platform_read_only
before insert or update or delete on public.site_payments
for each row execute function private.enforce_platform_read_only();

drop trigger if exists site_subscriptions_enforce_platform_read_only on public.site_subscriptions;
create trigger site_subscriptions_enforce_platform_read_only
before insert or update or delete on public.site_subscriptions
for each row execute function private.enforce_platform_read_only();

drop trigger if exists site_usage_events_enforce_platform_read_only on public.site_usage_events;
create trigger site_usage_events_enforce_platform_read_only
before insert or update or delete on public.site_usage_events
for each row execute function private.enforce_platform_read_only();

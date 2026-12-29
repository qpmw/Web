create or replace function private.guard_user_registration()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  settings_row record;
begin
  select
    ps.maintenance_mode,
    ps.read_only_mode,
    ps.registrations_enabled
  into settings_row
  from public.platform_settings ps
  where ps.singleton = true;

  if coalesce(settings_row.maintenance_mode, false) then
    raise exception using
      errcode = 'P0001',
      message = 'SPECISITE_MAINTENANCE',
      detail = 'New account registration is temporarily unavailable.';
  end if;

  if coalesce(settings_row.read_only_mode, false) then
    raise exception using
      errcode = 'P0001',
      message = 'SPECISITE_READ_ONLY',
      detail = 'New account registration is temporarily unavailable while the platform is read-only.';
  end if;

  if not coalesce(settings_row.registrations_enabled, false) then
    raise exception using
      errcode = 'P0001',
      message = 'SPECISITE_REGISTRATION_DISABLED',
      detail = 'New account registration is disabled by the platform administrator.';
  end if;

  return new;
end;
$function$;

revoke all on function private.guard_user_registration() from public, anon, authenticated;

drop trigger if exists auth_users_guard_platform_registration on auth.users;
create trigger auth_users_guard_platform_registration
before insert on auth.users
for each row execute function private.guard_user_registration();

create or replace function private.guard_payment_order_creation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  is_enabled boolean;
begin
  if tg_op = 'INSERT' then
    select ps.payments_enabled
      into is_enabled
    from public.platform_settings ps
    where ps.singleton = true;

    if not coalesce(is_enabled, false) then
      raise exception using
        errcode = 'P0001',
        message = 'SPECISITE_PAYMENTS_DISABLED',
        detail = 'New payment orders are disabled by the platform administrator.';
    end if;
  end if;

  return new;
end;
$function$;

revoke all on function private.guard_payment_order_creation() from public, anon, authenticated;

drop trigger if exists site_payments_guard_platform_toggle on public.site_payments;
create trigger site_payments_guard_platform_toggle
before insert on public.site_payments
for each row execute function private.guard_payment_order_creation();

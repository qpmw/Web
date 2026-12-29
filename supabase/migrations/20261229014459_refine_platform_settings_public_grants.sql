-- Correct the initial platform-settings grant model.
-- All columns in this table are deliberately non-secret operational flags.
-- Administrator identity is retained only in the append-only audit log.

alter table public.platform_settings
  drop column if exists updated_by;

revoke all on table public.platform_settings from anon, authenticated;
grant select on table public.platform_settings to anon, authenticated;
grant update (
  maintenance_mode, maintenance_message, maintenance_until, read_only_mode,
  registrations_enabled, site_creation_enabled, publishing_enabled,
  uploads_enabled, ai_enabled, payments_enabled
) on public.platform_settings to authenticated;

create or replace function private.touch_platform_settings()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  new.updated_at := pg_catalog.now();
  return new;
end;
$function$;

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
        auth.uid(),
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

revoke all on function private.touch_platform_settings() from public, anon, authenticated;
revoke all on function private.audit_platform_settings_change() from public, anon, authenticated;

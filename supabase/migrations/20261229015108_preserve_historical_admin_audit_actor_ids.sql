alter table public.admin_audit_log
  drop constraint if exists admin_audit_log_actor_user_id_fkey;

comment on column public.admin_audit_log.actor_user_id is
  'Historical actor UUID captured at event time. Deliberately has no foreign key so account deletion cannot rewrite prior audit records.';

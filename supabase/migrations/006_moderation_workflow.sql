create table public.property_moderation_audit (
  id uuid primary key default gen_random_uuid(),
  property_id uuid not null,
  previous_status public.property_status not null,
  new_status public.property_status not null,
  moderator_id uuid not null
    references public.profiles (id) on delete restrict,
  moderation_note text,
  decided_at timestamptz not null,
  transaction_id bigint not null,
  constraint property_moderation_audit_pending_origin
    check (previous_status = 'pending'),
  constraint property_moderation_audit_decision
    check (new_status in ('approved', 'rejected')),
  constraint property_moderation_audit_rejection_note
    check (
      new_status <> 'rejected'
      or nullif(btrim(moderation_note), '') is not null
    ),
  constraint property_moderation_audit_note_length
    check (moderation_note is null or char_length(moderation_note) <= 2000)
);

create index property_moderation_audit_property_decided_at_idx
  on public.property_moderation_audit (property_id, decided_at desc);

alter table public.property_moderation_audit enable row level security;

revoke all on table public.property_moderation_audit
  from public, anon, authenticated;
grant select on table public.property_moderation_audit to authenticated;

create policy property_moderation_audit_admin_read
on public.property_moderation_audit
for select
to authenticated
using (private.is_admin());

create function private.guard_property_moderation_audit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status is not distinct from old.status
     and new.moderation_note is not distinct from old.moderation_note
     and new.reviewed_by is not distinct from old.reviewed_by
     and new.reviewed_at is not distinct from old.reviewed_at
     and new.published_at is not distinct from old.published_at then
    return new;
  end if;

  -- Owner edits can unpublish an approved property or resubmit a rejection.
  if not private.is_admin()
     and old.status in ('approved', 'rejected')
     and new.status = 'pending'
     and new.moderation_note is not distinct from old.moderation_note
     and new.reviewed_by is not distinct from old.reviewed_by
     and new.reviewed_at is not distinct from old.reviewed_at
     and new.published_at is null then
    return new;
  end if;

  if not exists (
    select 1
    from public.property_moderation_audit as audit
    where audit.property_id = old.id
      and audit.previous_status = old.status
      and audit.new_status = new.status
      and audit.moderator_id = new.reviewed_by
      and audit.moderation_note is not distinct from new.moderation_note
      and audit.decided_at = new.reviewed_at
      and audit.transaction_id = pg_catalog.txid_current()
      and new.published_at is not distinct from
        case
          when audit.new_status = 'approved' then audit.decided_at
          else null
        end
  ) then
    raise exception 'Property moderation changes must use the moderation functions'
      using errcode = '42501';
  end if;

  return new;
end;
$$;

revoke all on function private.guard_property_moderation_audit()
  from public, anon, authenticated;

create trigger properties_require_moderation_audit
before update on public.properties
for each row execute function private.guard_property_moderation_audit();

create function private.transition_property_moderation(
  target_property_id uuid,
  target_status public.property_status,
  decision_note text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  moderator_id uuid := auth.uid();
  current_status public.property_status;
  decision_time timestamptz;
begin
  if not private.is_admin() then
    raise exception 'Only an administrator may moderate properties'
      using errcode = '42501';
  end if;

  if target_status is null
     or target_status not in ('approved', 'rejected') then
    raise exception 'The moderation decision must be approved or rejected'
      using errcode = '22023';
  end if;

  if decision_note is not null and char_length(decision_note) > 2000 then
    raise exception 'The moderation note cannot exceed 2000 characters'
      using errcode = '22023';
  end if;

  if target_status = 'rejected'
     and nullif(btrim(decision_note), '') is null then
    raise exception 'A rejection note is required'
      using errcode = '22023';
  end if;

  select property.status
  into current_status
  from public.properties as property
  where property.id = target_property_id
  for update;

  if not found then
    raise exception 'Property % does not exist', target_property_id
      using errcode = 'P0002';
  end if;

  if current_status <> 'pending' then
    raise exception 'Only pending properties may be moderated'
      using errcode = '55000';
  end if;

  decision_time := pg_catalog.clock_timestamp();

  insert into public.property_moderation_audit (
    property_id,
    previous_status,
    new_status,
    moderator_id,
    moderation_note,
    decided_at,
    transaction_id
  )
  values (
    target_property_id,
    current_status,
    target_status,
    moderator_id,
    decision_note,
    decision_time,
    pg_catalog.txid_current()
  );

  update public.properties
  set status = target_status,
      moderation_note = decision_note,
      reviewed_by = moderator_id,
      reviewed_at = decision_time,
      published_at = case
        when target_status = 'approved' then decision_time
        else null
      end
  where id = target_property_id;
end;
$$;

revoke all on function private.transition_property_moderation(
  uuid, public.property_status, text
) from public, anon, authenticated;

create function public.approve_property(
  p_property_id uuid,
  p_moderation_note text default null
)
returns void
language sql
security definer
set search_path = ''
as $$
  select private.transition_property_moderation(
    p_property_id,
    'approved'::public.property_status,
    p_moderation_note
  );
$$;

revoke all on function public.approve_property(uuid, text)
  from public, anon, authenticated;
grant execute on function public.approve_property(uuid, text)
  to authenticated;

create function public.reject_property(
  p_property_id uuid,
  p_moderation_note text
)
returns void
language sql
security definer
set search_path = ''
as $$
  select private.transition_property_moderation(
    p_property_id,
    'rejected'::public.property_status,
    p_moderation_note
  );
$$;

revoke all on function public.reject_property(uuid, text)
  from public, anon, authenticated;
grant execute on function public.reject_property(uuid, text)
  to authenticated;

create function public.finalize_property_image_publication(
  p_property_id uuid
)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  property_status public.property_status;
  published_image_count integer;
begin
  if not private.is_admin() then
    raise exception 'Only an administrator may publish property images'
      using errcode = '42501';
  end if;

  select property.status
  into property_status
  from public.properties as property
  where property.id = p_property_id
  for update;

  if not found then
    raise exception 'Property % does not exist', p_property_id
      using errcode = 'P0002';
  end if;

  if property_status <> 'approved' then
    raise exception 'Only approved properties may publish images'
      using errcode = '55000';
  end if;

  if exists (
    select 1
    from public.property_images as image
    where image.property_id = p_property_id
      and (
        (
          image.bucket_id = 'property-images-staging'
          and (
            not exists (
              select 1
              from storage.objects as public_object
              where public_object.bucket_id = 'property-images'
                and public_object.name = image.storage_path
            )
            or exists (
              select 1
              from storage.objects as staging_object
              where staging_object.bucket_id = 'property-images-staging'
                and staging_object.name = image.storage_path
            )
          )
        )
        or (
          image.bucket_id = 'property-images'
          and not exists (
            select 1
            from storage.objects as public_object
            where public_object.bucket_id = 'property-images'
              and public_object.name = image.storage_path
          )
        )
      )
  ) then
    raise exception 'Move every staging image to the public bucket before finalizing'
      using errcode = '55000';
  end if;

  update public.property_images
  set bucket_id = 'property-images'
  where property_id = p_property_id
    and bucket_id = 'property-images-staging';

  get diagnostics published_image_count = row_count;
  return published_image_count;
end;
$$;

revoke all on function public.finalize_property_image_publication(uuid)
  from public, anon, authenticated;
grant execute on function public.finalize_property_image_publication(uuid)
  to authenticated;

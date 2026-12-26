create function private.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.profiles as profile
    where profile.id = auth.uid()
      and profile.role = 'admin'::public.app_role
  );
$$;

revoke all on function private.is_admin() from public, anon, authenticated;
grant usage on schema private to authenticated;
grant execute on function private.is_admin() to authenticated;

create function private.guard_property_owner_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if private.is_admin() then
    return new;
  end if;

  if new.id is distinct from old.id
     or new.owner_id is distinct from old.owner_id
     or new.created_at is distinct from old.created_at
     or new.reviewed_by is distinct from old.reviewed_by
     or new.reviewed_at is distinct from old.reviewed_at
     or new.moderation_note is distinct from old.moderation_note then
    raise exception 'Only an administrator may change property ownership or moderation data';
  end if;

  if old.status = 'approved' then
    if new.published_at is distinct from old.published_at
       and new.published_at is not null then
      raise exception 'An owner cannot set a property publication date';
    end if;
    new.status := 'pending';
    new.published_at := null;
  elsif old.status = 'rejected' then
    if new.status not in ('rejected', 'pending') then
      raise exception 'A rejected property may only remain rejected or be resubmitted';
    end if;
    if new.published_at is distinct from old.published_at
       and new.published_at is not null then
      raise exception 'An owner cannot set a property publication date';
    end if;
    if new.status = 'pending' then
      new.published_at := null;
    end if;
  elsif old.status = 'pending' then
    if new.status <> 'pending' then
      raise exception 'An owner cannot change a pending property status';
    end if;
    if new.published_at is distinct from old.published_at then
      raise exception 'An owner cannot set a property publication date';
    end if;
  else
    raise exception 'This property status cannot be changed by its owner';
  end if;

  return new;
end;
$$;

revoke all on function private.guard_property_owner_update()
  from public, anon, authenticated;

create trigger properties_guard_owner_update
before update on public.properties
for each row execute function private.guard_property_owner_update();

create function private.guard_property_image_owner_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if private.is_admin() then
    return new;
  end if;

  if new.id is distinct from old.id
     or new.property_id is distinct from old.property_id
     or new.bucket_id is distinct from old.bucket_id
     or new.storage_path is distinct from old.storage_path
     or new.content_type is distinct from old.content_type
     or new.size_bytes is distinct from old.size_bytes
     or new.created_at is distinct from old.created_at then
    raise exception 'Only an administrator may change property image storage metadata';
  end if;

  return new;
end;
$$;

revoke all on function private.guard_property_image_owner_update()
  from public, anon, authenticated;

create trigger property_images_guard_owner_update
before update on public.property_images
for each row execute function private.guard_property_image_owner_update();

create function private.guard_report_owner_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if private.is_admin() then
    return new;
  end if;

  if new.id is distinct from old.id
     or new.property_id is distinct from old.property_id
     or new.reporter_id is distinct from old.reporter_id
     or new.status is distinct from old.status
     or new.moderated_by is distinct from old.moderated_by
     or new.moderated_at is distinct from old.moderated_at
     or new.created_at is distinct from old.created_at then
    raise exception 'Only an administrator may change report ownership or moderation data';
  end if;

  return new;
end;
$$;

revoke all on function private.guard_report_owner_update()
  from public, anon, authenticated;

create trigger reports_guard_owner_update
before update on public.reports
for each row execute function private.guard_report_owner_update();

revoke all on table
  public.profiles,
  public.wilayas,
  public.communes,
  public.properties,
  public.property_images,
  public.favorites,
  public.reports
from public, anon, authenticated;

grant usage on schema public to anon, authenticated;
grant usage on type
  public.property_deal_type,
  public.property_category,
  public.property_status
to anon, authenticated;
grant usage on type public.app_role, public.report_status to authenticated;

grant select on public.wilayas, public.communes to anon, authenticated;
grant insert, update, delete on public.wilayas, public.communes to authenticated;
grant usage, select on sequence public.wilayas_id_seq, public.communes_id_seq
  to authenticated;

grant select on public.properties, public.property_images to anon, authenticated;
grant insert, update, delete
  on public.properties, public.property_images to authenticated;

grant select, insert, update, delete on public.favorites, public.reports
  to authenticated;

grant select on public.profiles to authenticated;
grant update (display_name, phone) on public.profiles to authenticated;

create policy profiles_select_own_or_admin
on public.profiles
for select
to authenticated
using (id = auth.uid() or private.is_admin());

create policy profiles_update_own_or_admin
on public.profiles
for update
to authenticated
using (id = auth.uid() or private.is_admin())
with check (id = auth.uid() or private.is_admin());

create policy profiles_admin_all
on public.profiles
for all
to authenticated
using (private.is_admin())
with check (private.is_admin());

create policy wilayas_read_active
on public.wilayas
for select
to anon, authenticated
using (is_active);

create policy wilayas_admin_all
on public.wilayas
for all
to authenticated
using (private.is_admin())
with check (private.is_admin());

create policy communes_read_active
on public.communes
for select
to anon, authenticated
using (
  is_active
  and exists (
    select 1
    from public.wilayas as wilaya
    where wilaya.id = communes.wilaya_id
      and wilaya.is_active
  )
);

create policy communes_admin_all
on public.communes
for all
to authenticated
using (private.is_admin())
with check (private.is_admin());

create policy properties_read_approved
on public.properties
for select
to anon, authenticated
using (status = 'approved');

create policy properties_owner_read
on public.properties
for select
to authenticated
using (owner_id = auth.uid());

create policy properties_admin_all
on public.properties
for all
to authenticated
using (private.is_admin())
with check (private.is_admin());

create policy properties_owner_insert_pending
on public.properties
for insert
to authenticated
with check (
  owner_id = auth.uid()
  and status = 'pending'
  and moderation_note is null
  and reviewed_by is null
  and reviewed_at is null
  and published_at is null
);

create policy properties_owner_update
on public.properties
for update
to authenticated
using (
  owner_id = auth.uid()
  and status in ('pending', 'rejected', 'approved')
)
with check (
  owner_id = auth.uid()
  and status in ('pending', 'rejected')
);

create policy properties_owner_delete_unpublished
on public.properties
for delete
to authenticated
using (
  owner_id = auth.uid()
  and status in ('pending', 'rejected')
);

create policy property_images_read_approved_public
on public.property_images
for select
to anon, authenticated
using (
  bucket_id = 'property-images'
  and exists (
    select 1
    from public.properties as property
    where property.id = property_images.property_id
      and property.status = 'approved'
  )
);

create policy property_images_owner_read
on public.property_images
for select
to authenticated
using (
  exists (
    select 1
    from public.properties as property
    where property.id = property_images.property_id
      and property.owner_id = auth.uid()
  )
);

create policy property_images_admin_all
on public.property_images
for all
to authenticated
using (private.is_admin())
with check (private.is_admin());

create policy property_images_owner_insert_staging
on public.property_images
for insert
to authenticated
with check (
  bucket_id = 'property-images-staging'
  and exists (
    select 1
    from public.properties as property
    where property.id = property_images.property_id
      and property.owner_id = auth.uid()
      and property.status = 'pending'
  )
);

create policy property_images_owner_update_staging
on public.property_images
for update
to authenticated
using (
  bucket_id = 'property-images-staging'
  and exists (
    select 1
    from public.properties as property
    where property.id = property_images.property_id
      and property.owner_id = auth.uid()
      and property.status = 'pending'
  )
)
with check (
  bucket_id = 'property-images-staging'
  and exists (
    select 1
    from public.properties as property
    where property.id = property_images.property_id
      and property.owner_id = auth.uid()
      and property.status = 'pending'
  )
);

create policy property_images_owner_delete_staging
on public.property_images
for delete
to authenticated
using (
  bucket_id = 'property-images-staging'
  and exists (
    select 1
    from public.properties as property
    where property.id = property_images.property_id
      and property.owner_id = auth.uid()
      and property.status = 'pending'
  )
);

create policy favorites_owner_read
on public.favorites
for select
to authenticated
using (user_id = auth.uid());

create policy favorites_admin_all
on public.favorites
for all
to authenticated
using (private.is_admin())
with check (private.is_admin());

create policy favorites_owner_insert_approved
on public.favorites
for insert
to authenticated
with check (
  user_id = auth.uid()
  and exists (
    select 1
    from public.properties as property
    where property.id = favorites.property_id
      and property.status = 'approved'
  )
);

create policy favorites_owner_update_approved
on public.favorites
for update
to authenticated
using (user_id = auth.uid())
with check (
  user_id = auth.uid()
  and exists (
    select 1
    from public.properties as property
    where property.id = favorites.property_id
      and property.status = 'approved'
  )
);

create policy favorites_owner_delete
on public.favorites
for delete
to authenticated
using (user_id = auth.uid());

create policy reports_owner_read
on public.reports
for select
to authenticated
using (reporter_id = auth.uid());

create policy reports_admin_all
on public.reports
for all
to authenticated
using (private.is_admin())
with check (private.is_admin());

create policy reports_owner_insert_open
on public.reports
for insert
to authenticated
with check (
  reporter_id = auth.uid()
  and status = 'open'
  and moderated_by is null
  and moderated_at is null
);

create policy reports_owner_update_open
on public.reports
for update
to authenticated
using (reporter_id = auth.uid() and status = 'open')
with check (reporter_id = auth.uid() and status = 'open');

create policy reports_owner_delete_open
on public.reports
for delete
to authenticated
using (reporter_id = auth.uid() and status = 'open');

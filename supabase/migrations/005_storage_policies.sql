-- The public bucket is intentionally readable without authentication.
insert into storage.buckets (
  id,
  name,
  public,
  file_size_limit,
  allowed_mime_types
)
values
  (
    'property-images-staging',
    'property-images-staging',
    false,
    5242880,
    array['image/jpeg', 'image/png', 'image/webp']::text[]
  ),
  (
    'property-images',
    'property-images',
    true,
    5242880,
    array['image/jpeg', 'image/png', 'image/webp']::text[]
  )
on conflict (id) do update
set name = excluded.name,
    public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

alter table storage.objects enable row level security;

create function private.can_upload_staging_property_image(object_name text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_property_id text;
  existing_image_count bigint;
begin
  if object_name !~* '^properties/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$' then
    return false;
  end if;

  target_property_id := pg_catalog.lower((storage.foldername(object_name))[2]);

  -- Serialize concurrent uploads before enforcing the five-image cap.
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(target_property_id, 0)
  );

  if not exists (
    select 1
    from public.properties as property
    where property.id::text = target_property_id
      and property.owner_id = auth.uid()
      and property.status = 'pending'
  ) then
    return false;
  end if;

  select pg_catalog.count(*)
  into existing_image_count
  from storage.objects as object
  where object.bucket_id = 'property-images-staging'
    and pg_catalog.lower((storage.foldername(object.name))[2]) = target_property_id;

  return existing_image_count < 5;
end;
$$;

revoke all on function private.can_upload_staging_property_image(text)
  from public, anon, authenticated;
grant execute on function private.can_upload_staging_property_image(text)
  to authenticated;

create policy property_images_staging_admin_all
on storage.objects
for all
to authenticated
using (bucket_id = 'property-images-staging' and private.is_admin())
with check (bucket_id = 'property-images-staging' and private.is_admin());

create policy property_images_public_admin_select
on storage.objects
for select
to authenticated
using (bucket_id = 'property-images' and private.is_admin());

create policy property_images_public_admin_insert_approved
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'property-images'
  and private.is_admin()
  and name ~* '^properties/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$'
  and exists (
    select 1
    from public.properties as property
    where property.id::text = (storage.foldername(name))[2]
      and property.status = 'approved'
  )
);

create policy property_images_public_admin_update_approved
on storage.objects
for update
to authenticated
using (bucket_id = 'property-images' and private.is_admin())
with check (
  bucket_id = 'property-images'
  and private.is_admin()
  and name ~* '^properties/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$'
  and exists (
    select 1
    from public.properties as property
    where property.id::text = (storage.foldername(name))[2]
      and property.status = 'approved'
  )
);

create policy property_images_public_admin_delete
on storage.objects
for delete
to authenticated
using (bucket_id = 'property-images' and private.is_admin());

create policy property_images_staging_owner_select
on storage.objects
for select
to authenticated
using (
  bucket_id = 'property-images-staging'
  and name ~* '^properties/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$'
  and exists (
    select 1
    from public.properties as property
    where property.id::text = (storage.foldername(name))[2]
      and property.owner_id = auth.uid()
      and property.status = 'pending'
  )
);

create policy property_images_staging_owner_insert
on storage.objects
for insert
to authenticated
with check (
  bucket_id = 'property-images-staging'
  and private.can_upload_staging_property_image(name)
);

create policy property_images_staging_owner_update
on storage.objects
for update
to authenticated
using (
  bucket_id = 'property-images-staging'
  and name ~* '^properties/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$'
  and exists (
    select 1
    from public.properties as property
    where property.id::text = (storage.foldername(name))[2]
      and property.owner_id = auth.uid()
      and property.status = 'pending'
  )
)
with check (
  bucket_id = 'property-images-staging'
  and name ~* '^properties/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$'
  and exists (
    select 1
    from public.properties as property
    where property.id::text = (storage.foldername(name))[2]
      and property.owner_id = auth.uid()
      and property.status = 'pending'
  )
);

create policy property_images_staging_owner_delete
on storage.objects
for delete
to authenticated
using (
  bucket_id = 'property-images-staging'
  and name ~* '^properties/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|jpeg|png|webp)$'
  and exists (
    select 1
    from public.properties as property
    where property.id::text = (storage.foldername(name))[2]
      and property.owner_id = auth.uid()
      and property.status = 'pending'
  )
);

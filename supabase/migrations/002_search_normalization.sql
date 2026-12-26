alter table public.properties
  add column if not exists search_text text not null default '';

create function private.normalize_arabic_search(input_text text)
returns text
language sql
immutable
parallel safe
set search_path = ''
as $$
  select pg_catalog.btrim(
    pg_catalog.regexp_replace(
      pg_catalog.translate(
        pg_catalog.translate(
          pg_catalog.lower(coalesce(input_text, '')),
          'أإآٱىـ',
          'ااااي'
        ),
        'ًٌٍَُِّْٰٕٖٜٟٓٔٗ٘ٙٚٛٝٞ',
        ''
      ),
      '[[:space:]]+',
      ' ',
      'g'
    )
  );
$$;

create function private.build_property_search_text(
  property_title text,
  property_description text,
  property_wilaya_id bigint,
  property_commune_id bigint
)
returns text
language sql
stable
set search_path = ''
as $$
  select pg_catalog.btrim(
    pg_catalog.regexp_replace(
      pg_catalog.concat_ws(
        ' ',
        private.normalize_arabic_search(property_title),
        private.normalize_arabic_search(property_description),
        private.normalize_arabic_search(wilaya.name_ar),
        private.normalize_arabic_search(wilaya.name_fr),
        private.normalize_arabic_search(commune.name_ar),
        private.normalize_arabic_search(commune.name_fr)
      ),
      '[[:space:]]+',
      ' ',
      'g'
    )
  )
  from public.wilayas as wilaya
  join public.communes as commune
    on commune.wilaya_id = wilaya.id
   and commune.id = property_commune_id
  where wilaya.id = property_wilaya_id;
$$;

create function private.sync_property_search_text()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  new.search_text := private.build_property_search_text(
    new.title,
    new.description,
    new.wilaya_id,
    new.commune_id
  );
  return new;
end;
$$;

update public.properties as property
set search_text = private.build_property_search_text(
  property.title,
  property.description,
  property.wilaya_id,
  property.commune_id
);

create trigger properties_sync_search_text
before insert or update on public.properties
for each row execute function private.sync_property_search_text();

create function private.refresh_property_search_text_after_geography_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_table_name = 'wilayas' then
    update public.properties as property
    set search_text = private.build_property_search_text(
      property.title,
      property.description,
      property.wilaya_id,
      property.commune_id
    )
    where property.wilaya_id = new.id;
  elsif tg_table_name = 'communes' then
    update public.properties as property
    set search_text = private.build_property_search_text(
      property.title,
      property.description,
      property.wilaya_id,
      property.commune_id
    )
    where property.commune_id = new.id;
  else
    raise exception 'Unsupported table for search text refresh: %', tg_table_name;
  end if;

  return new;
end;
$$;

create trigger wilayas_refresh_property_search_text
after update of name_ar, name_fr on public.wilayas
for each row execute function private.refresh_property_search_text_after_geography_change();

create trigger communes_refresh_property_search_text
after update of name_ar, name_fr on public.communes
for each row execute function private.refresh_property_search_text_after_geography_change();

create index properties_search_text_gin_idx
  on public.properties
  using gin (pg_catalog.to_tsvector('pg_catalog.simple'::regconfig, search_text));

create index properties_commune_id_idx
  on public.properties (commune_id);

create index properties_price_dzd_idx
  on public.properties (price_dzd);

revoke all on function private.normalize_arabic_search(text)
  from public, anon, authenticated;
revoke all on function private.build_property_search_text(text, text, bigint, bigint)
  from public, anon, authenticated;
revoke all on function private.sync_property_search_text()
  from public, anon, authenticated;
revoke all on function private.refresh_property_search_text_after_geography_change()
  from public, anon, authenticated;

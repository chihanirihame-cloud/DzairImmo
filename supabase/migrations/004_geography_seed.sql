-- Initial subset for the wilayas currently supported by the app.
-- This is not the complete national commune register; validate the official
-- source and its licence before extending this seed for production.
insert into public.wilayas (code, name_ar, name_fr)
values
  ('06', 'بجاية', 'Béjaïa'),
  ('09', 'البليدة', 'Blida'),
  ('16', 'الجزائر', 'Alger'),
  ('25', 'قسنطينة', 'Constantine'),
  ('31', 'وهران', 'Oran'),
  ('42', 'تيبازة', 'Tipaza')
on conflict (code) do nothing;

with commune_seed (wilaya_code, name_ar, name_fr) as (
  values
    ('06', 'تيشي', 'Tichy'),
    ('09', 'البليدة', 'Blida'),
    ('16', 'حيدرة', 'Hydra'),
    ('25', 'الخروب', 'El Khroub'),
    ('31', 'بئر الجير', 'Bir El Djir'),
    ('42', 'شرشال', 'Cherchell')
)
insert into public.communes (wilaya_id, name_ar, name_fr)
select wilaya.id, commune_seed.name_ar, commune_seed.name_fr
from commune_seed
join public.wilayas as wilaya
  on wilaya.code = commune_seed.wilaya_code
on conflict (wilaya_id, name_ar) do nothing;

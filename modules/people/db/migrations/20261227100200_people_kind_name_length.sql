-- A certification type's name is 60 characters at most (exploratory pass 2026-12-27, #5: a
-- 300-character name saved, pushed the table off the screen and filled every warning).
--
-- 1. people_kinds_rules: as in 20261207100000_people_phase1.sql, plus the length. Checked on a
--    new or changed name only, so a type saved with a longer name before today can still be
--    archived, brought back or shortened. No existing name is changed.
-- 2. Version 0.7.1.

create or replace function public.people_kinds_rules()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  other text;
begin
  perform public.people_check_app_writer();
  if tg_op = 'DELETE' then
    if current_user in ('anon', 'authenticated') then
      raise exception 'Certifications can''t be deleted. Archive it instead.' using errcode = '42501';
    end if;
    return old;
  end if;

  new.name := nullif(btrim(new.name), '');
  new.notes := nullif(btrim(new.notes), '');
  if new.name is null then
    raise exception 'Add a name.' using errcode = '23514';
  end if;
  if char_length(new.name) > 60 and (tg_op = 'INSERT' or new.name is distinct from old.name) then
    raise exception 'Keep the name to 60 characters or fewer.' using errcode = '23514';
  end if;
  select k.name into other
  from public.certification_kinds k
  where k.client_id = new.client_id and lower(k.name) = lower(new.name) and k.id <> new.id;
  if other is not null then
    raise exception 'There''s already a certification called %.', other using errcode = '23505';
  end if;

  new.updated_at := now();
  if tg_op = 'UPDATE' then
    new.created_at := old.created_at;
  end if;
  return new;
end
$$;

update public.module_versions set version = '0.7.1', updated_at = now() where module = 'people';

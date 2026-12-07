create or replace function public.preserve_tombstone()
returns trigger
language plpgsql
set search_path = ''
as $function$
begin
  if old.deleted_at is not null and new.deleted_at is null then
    new.deleted_at := old.deleted_at;
  end if;

  if new.deleted_at is not null
     and tg_table_name in ('categories', 'products', 'customers', 'suppliers') then
    case tg_table_name
      when 'categories' then new.is_active := false;
      when 'products' then new.is_active := false;
      when 'customers' then new.is_active := false;
      when 'suppliers' then new.is_active := false;
    end case;
  end if;

  return new;
end;
$function$;

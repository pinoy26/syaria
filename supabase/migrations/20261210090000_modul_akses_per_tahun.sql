-- Kelola Fitur & Akses PER TAHUN ANGGARAN: pengaturan TA 2027 diatur di sesi TA 2027 dan tidak memengaruhi TA 2026.
-- TA sesi dikirim aplikasi lewat header permintaan "x-lantera-ta" (dipilih saat masuk); tanpa header = tahun berjalan (WIT).
-- TA yang belum punya pengaturan sendiri memakai pengaturan tahun sebelumnya terdekat; simpan pertama membuat milik sendiri.

alter table public.modul_akses add column if not exists tahun int;
update public.modul_akses set tahun = 2026 where tahun is null;
alter table public.modul_akses alter column tahun set not null;
alter table public.modul_akses drop constraint if exists modul_akses_pkey;
alter table public.modul_akses add constraint modul_akses_pkey primary key (tahun, modul);
-- titik awal TA 2027 = salinan pengaturan TA 2026 saat ini
insert into public.modul_akses (tahun, modul, nama, peran, kunci, catatan, diubah_pada, diubah_oleh)
select 2027, modul, nama, peran, kunci, catatan, now(), 'salinan pengaturan TA 2026'
  from public.modul_akses where tahun = 2026
on conflict do nothing;

create or replace function public.fn_ta_sesi()
returns int language plpgsql stable set search_path = public as $$
declare h text; t int;
begin
  begin h := nullif(current_setting('request.headers', true), '')::json->>'x-lantera-ta'; exception when others then h := null; end;
  if h ~ '^\d{4}$' then t := h::int; end if;
  if t between 2000 and 2100 then return t; end if;
  return extract(year from (now() at time zone 'Asia/Jayapura'))::int;
end $$;

-- tahun pengaturan yang berlaku untuk suatu TA: milik sendiri, atau tahun sebelumnya terdekat
create or replace function public.fn_tahun_modul(p_tahun int)
returns int language sql stable security definer set search_path = public as $$
  select coalesce((select max(tahun) from public.modul_akses where tahun <= p_tahun), (select min(tahun) from public.modul_akses));
$$;

create or replace function public.fn_modul_boleh(p_modul text)
returns boolean language sql stable security definer set search_path = public as $$
  select auth.uid() is null or public.fn_superadmin() or coalesce((
    select public.fn_peran() = any (m.peran) and not public.fn_peran() = any (m.kunci)
      from public.modul_akses m where m.modul = p_modul and m.tahun = public.fn_tahun_modul(public.fn_ta_sesi())), true);
$$;

create or replace function public.fn_jaga_modul()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_modul text := tg_argv[0]; m record;
begin
  if v_modul = 'usulan' then v_modul := case when public.fn_peran() = 'UNIT' then 'anggaran-usulan' else 'kelola-usulan' end; end if;
  if public.fn_modul_boleh(v_modul) then return null; end if;
  select * into m from public.modul_akses where modul = v_modul and tahun = public.fn_tahun_modul(public.fn_ta_sesi());
  raise exception 'Modul % sedang dikunci untuk peran Anda (TA %).%', coalesce(nullif(m.nama, ''), v_modul), public.fn_ta_sesi(),
    case when coalesce(m.catatan, '') <> '' then ' ' || m.catatan else '' end;
end $$;

drop function if exists public.simpan_modul_akses(jsonb);
create or replace function public.simpan_modul_akses(p_rows jsonb, p_tahun int default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r record; v_n int := 0; v_email text; v_th int := coalesce(p_tahun, public.fn_ta_sesi());
begin
  if not public.fn_superadmin() then raise exception 'Pengaturan fitur & akses hanya untuk Super admin.'; end if;
  if v_th < 2000 or v_th > 2100 then raise exception 'Tahun anggaran tidak valid.'; end if;
  if jsonb_typeof(coalesce(p_rows, 'null'::jsonb)) <> 'array' then raise exception 'Data pengaturan tidak valid.'; end if;
  select email into v_email from public.pengguna where id = auth.uid();
  -- TA yang masih mewarisi tahun lain: salin dulu seluruh pengaturan warisan agar modul yang tidak dikirim tetap sama
  if not exists (select 1 from public.modul_akses where tahun = v_th) then
    insert into public.modul_akses (tahun, modul, nama, peran, kunci, catatan, diubah_pada, diubah_oleh)
    select v_th, modul, nama, peran, kunci, catatan, now(), coalesce(v_email, '')
      from public.modul_akses where tahun = public.fn_tahun_modul(v_th);
  end if;
  for r in select * from jsonb_to_recordset(p_rows) as x(modul text, nama text, peran text[], kunci text[], catatan text) loop
    if r.modul is null or r.modul in ('ringkasan', 'kelola-user', 'kelola-fitur') then continue; end if;   -- modul tetap, tidak dapat dikunci
    if exists (select 1 from unnest(coalesce(r.peran, '{}') || coalesce(r.kunci, '{}')) p where p not in ('PERENCANAAN', 'KATIM', 'ADMIN', 'PIMPINAN', 'UNIT')) then
      raise exception 'Peran tidak dikenal pada modul %.', r.modul;
    end if;
    insert into public.modul_akses (tahun, modul, nama, peran, kunci, catatan, diubah_pada, diubah_oleh)
    values (v_th, r.modul, left(coalesce(r.nama, ''), 120), coalesce(r.peran, '{}'), coalesce(r.kunci, '{}'), left(btrim(coalesce(r.catatan, '')), 500), now(), coalesce(v_email, ''))
    on conflict (tahun, modul) do update set nama = excluded.nama, peran = excluded.peran, kunci = excluded.kunci, catatan = excluded.catatan,
                                             diubah_pada = now(), diubah_oleh = excluded.diubah_oleh;
    v_n := v_n + 1;
  end loop;
  return jsonb_build_object('disimpan', v_n, 'tahun', v_th);
end $$;
revoke all on function public.simpan_modul_akses(jsonb, int) from anon, public;
grant execute on function public.simpan_modul_akses(jsonb, int) to authenticated;

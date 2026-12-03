-- Kelola Fitur & Akses (Super admin): izin lihat per peran dan kunci modul dengan catatan.
-- Baris per modul (id halaman di nav.js). Tanpa baris = aturan bawaan aplikasi.
-- Super admin selalu dapat membuka semua modul. Modul yang mengubah data juga dijaga di database.

create table if not exists public.modul_akses (
  modul text primary key,
  nama text not null default '',
  peran text[] not null default '{}',      -- peran yang boleh melihat modul (selain Super admin)
  kunci text[] not null default '{}',      -- peran yang melihat modul dalam keadaan dikunci (dengan catatan)
  catatan text not null default '' check (length(catatan) <= 500),
  diubah_pada timestamptz not null default now(),
  diubah_oleh text not null default ''
);
alter table public.modul_akses enable row level security;
drop policy if exists modul_akses_lihat on public.modul_akses;
create policy modul_akses_lihat on public.modul_akses for select to authenticated using (public.fn_peran() <> '');
grant select on public.modul_akses to authenticated;

create or replace function public.simpan_modul_akses(p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r record; v_n int := 0; v_email text;
begin
  if not public.fn_superadmin() then raise exception 'Pengaturan fitur & akses hanya untuk Super admin.'; end if;
  if jsonb_typeof(coalesce(p_rows, 'null'::jsonb)) <> 'array' then raise exception 'Data pengaturan tidak valid.'; end if;
  select email into v_email from public.pengguna where id = auth.uid();
  for r in select * from jsonb_to_recordset(p_rows) as x(modul text, nama text, peran text[], kunci text[], catatan text) loop
    if r.modul is null or r.modul in ('ringkasan', 'kelola-user', 'kelola-fitur') then continue; end if;   -- modul tetap, tidak dapat dikunci
    if exists (select 1 from unnest(coalesce(r.peran, '{}') || coalesce(r.kunci, '{}')) p where p not in ('PERENCANAAN', 'ADMIN', 'PIMPINAN', 'UNIT')) then
      raise exception 'Peran tidak dikenal pada modul %.', r.modul;
    end if;
    insert into public.modul_akses (modul, nama, peran, kunci, catatan, diubah_pada, diubah_oleh)
    values (r.modul, left(coalesce(r.nama, ''), 120), coalesce(r.peran, '{}'), coalesce(r.kunci, '{}'), left(btrim(coalesce(r.catatan, '')), 500), now(), coalesce(v_email, ''))
    on conflict (modul) do update set nama = excluded.nama, peran = excluded.peran, kunci = excluded.kunci, catatan = excluded.catatan,
                                      diubah_pada = now(), diubah_oleh = excluded.diubah_oleh;
    v_n := v_n + 1;
  end loop;
  return jsonb_build_object('disimpan', v_n);
end $$;

-- boleh memakai modul (untuk penjaga database); tanpa baris pengaturan = boleh (aturan bawaan tetap berlaku di fungsi masing-masing)
create or replace function public.fn_modul_boleh(p_modul text)
returns boolean language sql stable security definer set search_path = public as $$
  select auth.uid() is null or public.fn_superadmin() or coalesce((
    select public.fn_peran() = any (m.peran) and not public.fn_peran() = any (m.kunci) from public.modul_akses m where m.modul = p_modul), true);
$$;

-- penjaga per pernyataan: argumen = id modul, atau 'usulan' (fakultas → Usulan Revisi, lainnya → Pemeriksaan Revisi)
create or replace function public.fn_jaga_modul()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_modul text := tg_argv[0]; m record;
begin
  if v_modul = 'usulan' then v_modul := case when public.fn_peran() = 'UNIT' then 'anggaran-usulan' else 'kelola-usulan' end; end if;
  if public.fn_modul_boleh(v_modul) then return null; end if;
  select * into m from public.modul_akses where modul = v_modul;
  raise exception 'Modul % sedang dikunci untuk peran Anda.%', coalesce(nullif(m.nama, ''), v_modul),
    case when coalesce(m.catatan, '') <> '' then ' ' || m.catatan else '' end;
end $$;

drop trigger if exists jaga_modul_usulan on public.usulan_revisi;
create trigger jaga_modul_usulan before insert or update or delete on public.usulan_revisi for each statement execute function public.fn_jaga_modul('usulan');
drop trigger if exists jaga_modul_disposisi on public.usulan_disposisi;
create trigger jaga_modul_disposisi before insert or update or delete on public.usulan_disposisi for each statement execute function public.fn_jaga_modul('usulan');
drop trigger if exists jaga_modul_salinan on public.usulan_salinan;
create trigger jaga_modul_salinan before insert or update or delete on public.usulan_salinan for each statement execute function public.fn_jaga_modul('anggaran-rkk');
drop trigger if exists jaga_modul_berita on public.pengumuman;
create trigger jaga_modul_berita before insert or update or delete on public.pengumuman for each statement execute function public.fn_jaga_modul('kelola-berita');
drop trigger if exists jaga_modul_rkk on public.anggaran_versi;
create trigger jaga_modul_rkk before insert or update or delete on public.anggaran_versi for each statement execute function public.fn_jaga_modul('kelola');
drop trigger if exists jaga_modul_periode on public.periode;
create trigger jaga_modul_periode before insert or update or delete on public.periode for each statement execute function public.fn_jaga_modul('kelola');
drop trigger if exists jaga_modul_unit on public.ref_unit;
create trigger jaga_modul_unit before insert or update or delete on public.ref_unit for each statement execute function public.fn_jaga_modul('kelola');

grant execute on function public.simpan_modul_akses(jsonb) to authenticated;

-- Tutup buku Tahun Anggaran
-- Mulai 1 Januari pukul 00.00 WIT, TA sebelumnya otomatis DITUTUP (dihitung dari tanggal, tanpa tombol):
--   * seluruh alur revisi terkunci untuk SEMUA peran: usulan revisi, baris & salinan (Belanja Redesain),
--     disposisi, periode revisi / DIPA Usulan, ambil alih anggaran fakultas;
--   * unggah/hapus data realisasi & RKK TA itu hanya Super admin (data final SAKTI 31 Des sering baru
--     terunduh awal Januari).
-- Super admin dapat "Buka sementara" sebuah TA sampai tanggal tertentu dengan alasan (tabel ta_buka).
-- Penjaga di tingkat database: tombol yang terlewat di tampilan tetap ditolak.

create table if not exists public.ta_buka (
  tahun  int primary key check (tahun between 2000 and 2100),
  sampai timestamptz not null,
  alasan text not null default '',
  oleh   text not null default '',
  waktu  timestamptz not null default now()
);
alter table public.ta_buka enable row level security;
drop policy if exists ta_buka_lihat on public.ta_buka;
create policy ta_buka_lihat on public.ta_buka for select to authenticated using (true);

create or replace function public.fn_ta_tutup(p_tahun int)
returns boolean language sql stable security definer set search_path = public as $$
  select p_tahun is not null
     and (now() at time zone 'Asia/Jayapura')::date > make_date(p_tahun, 12, 31)
     and not exists (select 1 from public.ta_buka b where b.tahun = p_tahun and b.sampai > now());
$$;
grant execute on function public.fn_ta_tutup(int) to authenticated;

-- penjaga per baris. tg_argv[0] = asal tahun: 'tahun' (kolom tahun) | 'usulan' (lewat usulan_id) | 'periode' (kolom tanggal periode)
--                   tg_argv[1] = 'revisi' (semua peran ditolak) | 'data' (hanya Super admin yang boleh)
create or replace function public.fn_jaga_ta()
returns trigger language plpgsql security definer set search_path = public as $$
declare j jsonb; th int[]; t int;
begin
  -- proses sistem/migrasi (tanpa pengguna) dan perubahan berantai dari pemicu lain (mis. FK on delete set null)
  if auth.uid() is null or pg_trigger_depth() > 1 then return coalesce(new, old); end if;
  if tg_argv[1] = 'data' and public.fn_superadmin() then return coalesce(new, old); end if;
  foreach j in array array[case when tg_op <> 'INSERT' then to_jsonb(old) end, case when tg_op <> 'DELETE' then to_jsonb(new) end] loop
    continue when j is null;
    t := case tg_argv[0]
           when 'tahun'   then (j->>'tahun')::int
           when 'usulan'  then (select u.tahun from public.usulan_revisi u where u.id = (j->>'usulan_id')::bigint)
           when 'periode' then extract(year from (j->>'periode')::date)::int
         end;
    if t is not null then th := th || t; end if;
  end loop;
  foreach t in array coalesce(th, '{}') loop
    if public.fn_ta_tutup(t) then
      raise exception 'Tahun Anggaran % sudah ditutup (tutup buku 31 Desember %). %', t, t,
        case when tg_argv[1] = 'data' then 'Hanya Super admin yang dapat mengunggah atau menghapus data TA yang sudah ditutup.'
             else 'Data hanya dapat dilihat; revisi tidak dapat dibuat atau diubah lagi.' end;
    end if;
  end loop;
  return coalesce(new, old);
end $$;

drop trigger if exists jaga_ta_usulan on public.usulan_revisi;
create trigger jaga_ta_usulan before insert or update or delete on public.usulan_revisi
  for each row execute function public.fn_jaga_ta('tahun', 'revisi');
drop trigger if exists jaga_ta_baris on public.usulan_revisi_baris;
create trigger jaga_ta_baris before insert or update or delete on public.usulan_revisi_baris
  for each row execute function public.fn_jaga_ta('usulan', 'revisi');
drop trigger if exists jaga_ta_salinan on public.usulan_salinan;
create trigger jaga_ta_salinan before insert or update or delete on public.usulan_salinan
  for each row execute function public.fn_jaga_ta('usulan', 'revisi');
drop trigger if exists jaga_ta_disposisi on public.usulan_disposisi;
create trigger jaga_ta_disposisi before insert or update or delete on public.usulan_disposisi
  for each row execute function public.fn_jaga_ta('usulan', 'revisi');
drop trigger if exists jaga_ta_alih on public.gabungan_alih;
create trigger jaga_ta_alih before insert or update or delete on public.gabungan_alih
  for each row execute function public.fn_jaga_ta('usulan', 'revisi');
drop trigger if exists jaga_ta_periode_revisi on public.periode_revisi;
create trigger jaga_ta_periode_revisi before insert or update or delete on public.periode_revisi
  for each row execute function public.fn_jaga_ta('tahun', 'revisi');
drop trigger if exists jaga_ta_rkk on public.anggaran_versi;
create trigger jaga_ta_rkk before insert or update or delete on public.anggaran_versi
  for each row execute function public.fn_jaga_ta('tahun', 'data');
drop trigger if exists jaga_ta_periode on public.periode;
create trigger jaga_ta_periode before insert or update or delete on public.periode
  for each row execute function public.fn_jaga_ta('periode', 'data');

-- Super admin: buka sementara TA yang sudah ditutup (p_sampai kosong / lewat = tutup kembali sekarang)
create or replace function public.atur_buka_ta(p_tahun int, p_sampai timestamptz, p_alasan text)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.fn_superadmin() then raise exception 'Hanya Super admin yang dapat membuka Tahun Anggaran yang sudah ditutup.'; end if;
  if p_tahun is null or p_tahun < 2000 or p_tahun > 2100 then raise exception 'Tahun anggaran tidak valid.'; end if;
  if p_sampai is null or p_sampai <= now() then
    delete from public.ta_buka where tahun = p_tahun;
    return jsonb_build_object('tahun', p_tahun, 'status', 'ditutup');
  end if;
  if p_sampai > now() + interval '90 days' then raise exception 'Buka sementara paling lama 90 hari.'; end if;
  if coalesce(btrim(p_alasan), '') = '' then raise exception 'Alasan membuka TA % wajib diisi.', p_tahun; end if;
  insert into public.ta_buka (tahun, sampai, alasan, oleh, waktu)
  values (p_tahun, p_sampai, btrim(p_alasan), coalesce((select email from public.pengguna where id = auth.uid()), ''), now())
  on conflict (tahun) do update set sampai = excluded.sampai, alasan = excluded.alasan, oleh = excluded.oleh, waktu = now();
  return jsonb_build_object('tahun', p_tahun, 'status', 'dibuka', 'sampai', p_sampai);
end $$;
revoke all on function public.atur_buka_ta(int, timestamptz, text) from anon, public;
grant execute on function public.atur_buka_ta(int, timestamptz, text) to authenticated;

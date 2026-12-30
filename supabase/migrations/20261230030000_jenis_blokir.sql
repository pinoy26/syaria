-- JENIS BLOKIR: setiap blokir tetap bertanda MANDIRI (diusulkan satker, mis. sebaran target total dari pusat) atau
-- TERPUSAT (dipasang/dibuka langsung oleh pusat). Tanda * di RKK SAKTI sama untuk semua jenis, jadi jenis dicatat di LANTERA.
-- Perubahan blokir (pasang/buka) hanya Admin Utama, wajib jenis + dasar surat + alasan; ikut dibawa ke revisi berikutnya.
-- Blokir TA 2026 (66 detail, Rp297.748.000) seluruhnya MANDIRI (keputusan pengguna 30 Des 2026).
alter table public.blokir_tetap add column if not exists jenis text not null default 'MANDIRI';
alter table public.blokir_tetap drop constraint if exists blokir_tetap_jenis_check;
alter table public.blokir_tetap add constraint blokir_tetap_jenis_check check (jenis in ('MANDIRI', 'TERPUSAT'));
alter table public.blokir_log add column if not exists jenis text;
alter table public.blokir_log add column if not exists dasar text not null default '';

CREATE OR REPLACE FUNCTION public.fn_bawa_blokir(p_dari bigint, p_ke bigint)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_n int; v_rev int;
begin
  delete from public.blokir_tinjau where versi_id = p_ke;
  delete from public.blokir_tetap where versi_id = p_ke;
  delete from public.blokir_penetapan where versi_id = p_ke;
  drop table if exists _bl_lama; drop table if exists _bl_baru;
  create temp table if not exists _bl_lama (id bigint, nilai bigint, jenis text, sub text, akun text, j1 text, j2 text, u text, occ int, occ2 int, uraian text, pas bigint) on commit drop;
  create temp table if not exists _bl_baru (id bigint, jumlah bigint, blokir boolean, sub text, akun text, j1 text, j2 text, u text, occ int, occ2 int, uraian text, pas bigint) on commit drop;
  delete from _bl_lama; delete from _bl_baru;
  -- semua detail bertanda * (termasuk yang blokirnya Rp 0) + detail berblokir tetap
  insert into _bl_lama select a.id, coalesce(t.nilai, 0), coalesce(t.jenis, 'MANDIRI'), a.sub, a.akun, fn_norm(a.judul), fn_norm(a.judul2), fn_norm(a.uraian),
         row_number() over (partition by a.sub, a.akun, fn_norm(a.judul), fn_norm(a.judul2), fn_norm(a.uraian) order by a.urutan),
         row_number() over (partition by a.sub, a.akun, fn_norm(a.uraian) order by a.urutan), a.uraian, null
    from public.anggaran a left join public.blokir_tetap t on t.versi_id = p_dari and t.anggaran_id = a.id
   where a.versi_id = p_dari and (a.blokir or t.nilai is not null);
  insert into _bl_baru select a.id, a.jumlah, a.blokir, a.sub, a.akun, fn_norm(a.judul), fn_norm(a.judul2), fn_norm(a.uraian),
         row_number() over (partition by a.sub, a.akun, fn_norm(a.judul), fn_norm(a.judul2), fn_norm(a.uraian) order by a.urutan),
         row_number() over (partition by a.sub, a.akun, fn_norm(a.uraian) order by a.urutan), a.uraian, null
    from public.anggaran a where a.versi_id = p_ke;
  -- tahap 1: header & uraian sama (urut kemunculan)
  update _bl_lama l set pas = b.id from _bl_baru b
   where b.sub = l.sub and b.akun = l.akun and b.j1 = l.j1 and b.j2 = l.j2 and b.u = l.u and b.occ = l.occ;
  update _bl_baru b set pas = l.id from _bl_lama l where l.pas = b.id;
  -- tahap 2: header berubah, uraian sama (urut kemunculan)
  update _bl_lama l set pas = b.id from _bl_baru b
   where l.pas is null and b.pas is null and b.sub = l.sub and b.akun = l.akun and b.u = l.u and b.occ2 = l.occ2;
  update _bl_baru b set pas = l.id from _bl_lama l where l.pas = b.id and b.pas is null;
  insert into public.blokir_tetap (versi_id, anggaran_id, nilai, jenis)
  select p_ke, b.id, least(l.nilai, b.jumlah), l.jenis from _bl_lama l join _bl_baru b on b.id = l.pas where least(l.nilai, b.jumlah) > 0;
  get diagnostics v_n = row_count;
  insert into public.blokir_tinjau (versi_id, jenis, anggaran_id, uraian, nilai)
  select p_ke, 'turun', b.id, b.sub || ' · ' || b.akun || ' · ' || b.uraian, l.nilai from _bl_lama l join _bl_baru b on b.id = l.pas where l.nilai > b.jumlah
  union all
  select p_ke, 'hilang', null, l.sub || ' · ' || l.akun || ' · ' || l.uraian, l.nilai from _bl_lama l where l.pas is null and l.nilai > 0
  union all
  select p_ke, 'baru', b.id, b.sub || ' · ' || b.akun || ' · ' || b.uraian, 0 from _bl_baru b where b.pas is null and b.blokir;
  select revisi_ke into v_rev from public.anggaran_versi where id = p_dari;
  insert into public.blokir_penetapan (versi_id, total, fa_posisi, oleh, catatan, sumber, dari_versi)
  values (p_ke, (select coalesce(sum(nilai), 0) from public.blokir_tetap where versi_id = p_ke), null, 'otomatis',
          'dibawa dari DIPA – Revisi ke ' || coalesce(v_rev::text, '?'), 'bawa', p_dari);
  insert into public.blokir_log (versi_id, aksi, baru, alasan, oleh)
  values (p_ke, 'bawa', (select total from public.blokir_penetapan where versi_id = p_ke), 'dari Revisi ke ' || coalesce(v_rev::text, '?'), 'otomatis');
  return v_n;
end $function$;

drop function if exists public.ubah_blokir_tetap(bigint, bigint, bigint, text);
create or replace function public.ubah_blokir_tetap(p_versi_id bigint, p_anggaran_id bigint, p_nilai bigint, p_alasan text,
                                                    p_jenis text default 'MANDIRI', p_dasar text default '')
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare a record; v_lama bigint; v_jenis_lama text; v_email text; v_jenis text := upper(coalesce(nullif(btrim(p_jenis), ''), 'MANDIRI'));
begin
  if not public.fn_pengelola() then raise exception 'Blokir hanya dapat diubah Admin Utama.'; end if;
  if not exists (select 1 from public.blokir_penetapan where versi_id = p_versi_id) then raise exception 'Blokir versi ini belum dikunci.'; end if;
  if v_jenis not in ('MANDIRI', 'TERPUSAT') then raise exception 'Jenis blokir harus Mandiri atau Terpusat.'; end if;
  if coalesce(btrim(p_dasar), '') = '' then raise exception 'Dasar surat wajib diisi (nomor ND/surat pusat atau surat satker).'; end if;
  if coalesce(btrim(p_alasan), '') = '' then raise exception 'Alasan perubahan blokir wajib diisi.'; end if;
  select * into a from public.anggaran where id = p_anggaran_id and versi_id = p_versi_id;
  if not found then raise exception 'Detail anggaran tidak ditemukan pada versi ini.'; end if;
  if p_nilai is null or p_nilai < 0 or p_nilai > a.jumlah then raise exception 'Nilai blokir harus antara Rp 0 dan jumlah detail (Rp %).', public.fn_rp(a.jumlah); end if;
  select nilai, jenis into v_lama, v_jenis_lama from public.blokir_tetap where versi_id = p_versi_id and anggaran_id = p_anggaran_id;
  if p_nilai = 0 then delete from public.blokir_tetap where versi_id = p_versi_id and anggaran_id = p_anggaran_id;
  else insert into public.blokir_tetap (versi_id, anggaran_id, nilai, jenis) values (p_versi_id, p_anggaran_id, p_nilai, v_jenis)
       on conflict (versi_id, anggaran_id) do update set nilai = excluded.nilai, jenis = excluded.jenis; end if;
  update public.blokir_penetapan set total = (select coalesce(sum(nilai), 0) from public.blokir_tetap where versi_id = p_versi_id), sumber = 'manual' where versi_id = p_versi_id;
  delete from public.blokir_tinjau where versi_id = p_versi_id and anggaran_id = p_anggaran_id;
  v_email := coalesce((select email from public.pengguna where id = auth.uid()), '');
  insert into public.blokir_log (versi_id, anggaran_id, aksi, lama, baru, alasan, oleh, jenis, dasar)
  values (p_versi_id, p_anggaran_id, case when p_nilai > coalesce(v_lama, 0) then 'pasang' when p_nilai < coalesce(v_lama, 0) then 'buka' else 'ubah' end,
          coalesce(v_lama, 0), p_nilai, btrim(p_alasan), v_email, v_jenis, btrim(p_dasar));
  perform public.fn_rambat_blokir(p_versi_id);   -- nilai & jenis baru ikut dibawa ke revisi berikutnya
  return jsonb_build_object('anggaran_id', p_anggaran_id, 'lama', coalesce(v_lama, 0), 'baru', p_nilai, 'jenis', v_jenis);
end $$;
revoke all on function public.ubah_blokir_tetap(bigint, bigint, bigint, text, text, text) from anon, public;
grant execute on function public.ubah_blokir_tetap(bigint, bigint, bigint, text, text, text) to authenticated;

-- PERBAIKAN: DELETE tanpa WHERE ditolak Supabase (pg_safeupdate) untuk permintaan dari aplikasi
-- ("DELETE requires a WHERE clause" saat unggah RKK & simpan aturan unit kerja). Tabel sementara dikosongkan dengan WHERE true.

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
  delete from _bl_lama where true; delete from _bl_baru where true;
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

CREATE OR REPLACE FUNCTION public.simpan_aturan_unit(p_tahun integer, p_rows jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r jsonb; i int := 0; v_kro text; v_komp text; v_jenis text; v_kode text; v_kat text; v_unit text; v_n int;
begin
  if not public.fn_superadmin() then raise exception 'Hanya Super admin yang dapat mengubah aturan unit kerja.'; end if;
  if p_tahun is null or p_tahun < 2000 or p_tahun > 2100 then raise exception 'Tahun anggaran tidak valid.'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'Aturan unit kerja tidak boleh kosong.'; end if;
  create temp table if not exists _aturan_baru (urut int, kro text, komponen text, jenis_aturan text, kode text, kategori text, unit text, keterangan text) on commit drop;
  delete from _aturan_baru where true;
  for r in select * from jsonb_array_elements(p_rows) loop
    i := i + 1;
    v_kro := upper(btrim(coalesce(r->>'kro', '*'))); v_komp := btrim(coalesce(r->>'komponen', ''));
    v_jenis := upper(btrim(coalesce(r->>'jenis_aturan', ''))); v_kode := upper(btrim(coalesce(r->>'kode', '')));
    v_kat := btrim(coalesce(r->>'kategori', '')); v_unit := btrim(coalesce(r->>'unit', ''));
    if v_kro = '' then v_kro := '*'; end if;
    if v_kro <> '*' and v_kro !~ '^[A-Z0-9]{3}$' then raise exception 'Baris %: KRO harus 3 huruf/angka (mis. BGC) atau * untuk semua KRO.', i; end if;
    if v_komp !~ '^\d{3}$' then raise exception 'Baris %: komponen harus 3 angka (mis. 062).', i; end if;
    if v_jenis not in ('KODE_LENGKAP', 'HURUF_PERTAMA', 'KOMPONEN') then raise exception 'Baris %: jenis aturan tidak dikenal.', i; end if;
    if v_jenis = 'KODE_LENGKAP' and v_kode !~ '^[A-Z0-9]{2}$' then raise exception 'Baris %: kode lengkap sub komponen harus 2 huruf/angka (mis. AA).', i; end if;
    if v_jenis = 'HURUF_PERTAMA' and v_kode !~ '^[A-Z]$' then raise exception 'Baris %: aturan huruf pertama memakai 1 huruf (mis. A untuk AA, AB, …).', i; end if;
    if v_jenis = 'KOMPONEN' then v_kode := '*'; end if;
    if v_kat not in ('Fakultas', 'Rektorat') then raise exception 'Baris %: kategori harus Fakultas atau Rektorat.', i; end if;
    if v_unit = '' or lower(v_unit) = 'lainnya' then raise exception 'Baris %: nama unit wajib diisi (bukan "Lainnya").', i; end if;
    insert into _aturan_baru values (i, v_kro, v_komp, v_jenis, v_kode, v_kat, v_unit, btrim(coalesce(r->>'keterangan', '')));
  end loop;
  select count(*) into v_n from (select 1 from _aturan_baru group by kro, komponen, jenis_aturan, kode having count(*) > 1) d;
  if v_n > 0 then
    raise exception 'Ada aturan ganda: %', (select string_agg(distinct 'komponen ' || komponen || ' ' || lower(replace(jenis_aturan, '_', ' ')) || ' ' || kode || ' (KRO ' || kro || ')', '; ')
      from (select komponen, jenis_aturan, kode, kro from _aturan_baru group by 1, 2, 3, 4 having count(*) > 1) d);
  end if;
  delete from public.ref_unit where tahun = p_tahun;
  insert into public.ref_unit (tahun, kro, komponen, jenis_aturan, kode, kategori, unit, keterangan)
  select p_tahun, kro, komponen, jenis_aturan, kode, kategori, unit, keterangan from _aturan_baru order by urut;
  return jsonb_build_object('tahun', p_tahun, 'baris', i);
end $function$;

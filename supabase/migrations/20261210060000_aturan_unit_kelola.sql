-- Aturan unit kerja dikelola di LANTERA (Kelola Data → Aturan unit kerja) + gerbang unggah RKK
-- 1. simpan_aturan_unit(tahun, rows): Super admin mengganti seluruh aturan satu TA sekaligus, dengan validasi bentuk kode.
-- 2. terapkan_aturan_rkk(tahun): memetakan ulang semua versi RKK TA itu memakai aturan terbaru.
-- 3. simpan_rkk_lengkap: unggahan RKK DITOLAK bila ada item tanpa unit kerja ("Lainnya") atau kode sub komponen
--    pada komponen alokasi fakultas/unit (aturan huruf pertama) tidak 2 huruf. Tidak ada data setengah jadi.

create or replace function public.simpan_aturan_unit(p_tahun int, p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; i int := 0; v_kro text; v_komp text; v_jenis text; v_kode text; v_kat text; v_unit text; v_n int;
begin
  if not public.fn_superadmin() then raise exception 'Hanya Super admin yang dapat mengubah aturan unit kerja.'; end if;
  if p_tahun is null or p_tahun < 2000 or p_tahun > 2100 then raise exception 'Tahun anggaran tidak valid.'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'Aturan unit kerja tidak boleh kosong.'; end if;
  create temp table if not exists _aturan_baru (urut int, kro text, komponen text, jenis_aturan text, kode text, kategori text, unit text, keterangan text) on commit drop;
  delete from _aturan_baru;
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
end $$;
revoke all on function public.simpan_aturan_unit(int, jsonb) from anon, public;
grant execute on function public.simpan_aturan_unit(int, jsonb) to authenticated;

create or replace function public.terapkan_aturan_rkk(p_tahun int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_n int; v_lain int;
begin
  if not (public.fn_superadmin() or public.fn_hak('unggah')) then raise exception 'Anda tidak memiliki hak mengelola data.'; end if;
  update public.anggaran a set kategori = m.kategori, unit = m.unit
    from (select x.id, u.kategori, u.unit
            from public.anggaran x join public.anggaran_versi v on v.id = x.versi_id and v.tahun = p_tahun
            cross join lateral public.fn_unit(x.kro, x.komp, x.sub, p_tahun) u) m
   where a.id = m.id and (a.kategori is distinct from m.kategori or a.unit is distinct from m.unit);
  get diagnostics v_n = row_count;
  select count(*) into v_lain from public.anggaran a join public.anggaran_versi v on v.id = a.versi_id
   where v.tahun = p_tahun and a.unit = 'Lainnya';
  return jsonb_build_object('tahun', p_tahun, 'baris', v_n, 'lainnya', v_lain);
end $$;
revoke all on function public.terapkan_aturan_rkk(int) from anon, public;
grant execute on function public.terapkan_aturan_rkk(int) to authenticated;

CREATE OR REPLACE FUNCTION public.simpan_rkk_lengkap(p_tahun integer, p_posisi date, p_nama_file text, p_rows jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_email text := coalesce((select email from public.pengguna where id = auth.uid()), '');
  v_id bigint; v_item int; v_pagu bigint; v_bintang int; v_pagu_bintang bigint; v_akun int; v_lain_n int; v_lain_s bigint; v_lain_daftar text;
begin
  if not public.fn_hak('unggah') then raise exception 'Anda tidak memiliki hak mengelola data (unggah RKK/realisasi & pemetaan unit).'; end if;
  if p_tahun is null or p_tahun < 2000 or p_tahun > 2100 then raise exception 'Tahun anggaran tidak valid: %', p_tahun; end if;
  if p_posisi is null then raise exception 'Tanggal posisi RKK wajib diisi.'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'Tidak ada item RKK yang dikirim.'; end if;

  insert into public.anggaran_versi as v (tahun, posisi, nama_file, diunggah_oleh)
  values (p_tahun, p_posisi, coalesce(p_nama_file, ''), v_email)
  on conflict (tahun, posisi) do update
    set nama_file = excluded.nama_file, diunggah_pada = now(), diunggah_oleh = excluded.diunggah_oleh
  returning id into v_id;

  delete from public.anggaran where versi_id = v_id;

  insert into public.anggaran (versi_id, urutan, prog, prog_n, keg, keg_n, kro, kro_n, ro, ro_n, komp, komp_n,
                               sub, sub_n, akun, akun_n, sumber, kategori, unit, judul, judul2, uraian,
                               volume, satuan, harga, jumlah, blokir)
  select v_id, d.urutan, d.prog, d.prog_n, d.keg, d.keg_n, d.kro, d.kro_n, d.ro, d.ro_n, lpad(d.komp, 3, '0'), d.komp_n,
         d.sub, d.sub_n, d.akun, d.akun_n, coalesce(d.sumber, ''), u.kategori, u.unit,
         coalesce(d.judul, ''), coalesce(d.judul2, ''), d.uraian, d.volume, coalesce(d.satuan, ''), d.harga,
         coalesce(d.jumlah, 0), coalesce(d.blokir, false)
  from jsonb_to_recordset(p_rows) as d(
         urutan int, prog text, prog_n text, keg text, keg_n text, kro text, kro_n text, ro text, ro_n text,
         komp text, komp_n text, sub text, sub_n text, akun text, akun_n text, sumber text,
         judul text, judul2 text, uraian text, volume numeric, satuan text, harga numeric, jumlah bigint, blokir boolean)
  cross join lateral public.fn_unit(d.kro, d.komp, d.sub, p_tahun) u;

  -- GERBANG: setiap item wajib punya unit kerja; kode sub komponen di komponen yang dipetakan menurut huruf
  -- pertama (alokasi fakultas, mis. 062/067) wajib 2 huruf. Gagal = seluruh unggahan dibatalkan (versi lama tetap).
  select count(*), coalesce(sum(jumlah), 0), string_agg(distinct x.sub || ' ' || coalesce(x.sub_n, ''), '; ')
    into v_lain_n, v_lain_s, v_lain_daftar
    from public.anggaran x where x.versi_id = v_id and x.unit = 'Lainnya';
  if v_lain_n > 0 then
    raise exception 'RKK ditolak: % item (Rp %) belum punya unit kerja — sub komponen: %. Tambahkan aturannya di Kelola Data → Aturan unit kerja TA %, lalu unggah lagi.',
      v_lain_n, replace(to_char(v_lain_s, 'FM999,999,999,999,999'), ',', '.'), left(v_lain_daftar, 600), p_tahun;
  end if;
  select string_agg(distinct x.sub || ' ' || coalesce(x.sub_n, ''), '; ') into v_lain_daftar
    from public.anggaran x
   where x.versi_id = v_id and split_part(x.sub, '.', 2) !~ '^[A-Z]{2}$'
     and exists (select 1 from public.ref_unit r where r.tahun = public.fn_tahun_pemetaan_unit(p_tahun)
                  and r.jenis_aturan = 'HURUF_PERTAMA' and r.komponen = x.komp);
  if v_lain_daftar is not null then
    raise exception 'RKK ditolak: kode sub komponen harus 2 huruf (mis. AA) pada komponen alokasi fakultas/unit — tidak sesuai: %.', left(v_lain_daftar, 600);
  end if;

  select count(*), coalesce(sum(jumlah), 0), count(*) filter (where blokir), coalesce(sum(jumlah) filter (where blokir), 0)
    into v_item, v_pagu, v_bintang, v_pagu_bintang
    from public.anggaran where versi_id = v_id;
  update public.anggaran_versi
     set jumlah_item = v_item, pagu = v_pagu, item_blokir = v_bintang, pagu_item_blokir = v_pagu_bintang
   where id = v_id;

  -- pemetaan sumber dana tahun itu diperbarui dari RKK yang sama (menggantikan simpan_rkk)
  delete from public.ref_sumber_dana where tahun = p_tahun;
  insert into public.ref_sumber_dana (tahun, kunci, prog, kro, ro, sub, akun, sumber)
  select distinct on (k) p_tahun, k, prog, kro, ro, sub, akun, sumber
    from (select prog || '|' || kro || '|' || ro || '|' || sub || '|' || akun as k, prog, kro, ro, sub, akun, sumber
            from public.anggaran where versi_id = v_id and sumber <> '') x
   order by k;
  get diagnostics v_akun = row_count;

  return jsonb_build_object('versi', v_id, 'tahun', p_tahun, 'posisi', p_posisi, 'jumlah_item', v_item, 'pagu', v_pagu,
                            'item_blokir', v_bintang, 'pagu_item_blokir', v_pagu_bintang, 'akun_sumber', v_akun);
end;
$function$;

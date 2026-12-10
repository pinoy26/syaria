-- RKK per Tahun Anggaran + perbaikan RKK TA 2027 (posisi 9 Des 2026)
-- 1. Tanggal posisi RKK unik PER TAHUN, bukan untuk semua tahun. Sebelumnya unggah RKK TA 2026 bertanggal
--    sama dengan RKK TA 2027 akan menimpa versi 2027 diam-diam (dan mengubah tahunnya).
alter table public.anggaran_versi drop constraint if exists anggaran_versi_posisi_key;
alter table public.anggaran_versi drop constraint if exists anggaran_versi_tahun_posisi_key;
alter table public.anggaran_versi add constraint anggaran_versi_tahun_posisi_key unique (tahun, posisi);

CREATE OR REPLACE FUNCTION public.simpan_rkk_lengkap(p_tahun integer, p_posisi date, p_nama_file text, p_rows jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_email text := coalesce((select email from public.pengguna where id = auth.uid()), '');
  v_id bigint; v_item int; v_pagu bigint; v_bintang int; v_pagu_bintang bigint; v_akun int;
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

-- 2. Hapus RKK menurut tahun + posisi (versi lama hapus_rkk(date) tetap ada untuk kompatibilitas)
create or replace function public.hapus_rkk(p_posisi date, p_tahun int)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.fn_hak('unggah') then raise exception 'Anda tidak memiliki hak mengelola data (unggah RKK/realisasi & pemetaan unit).'; end if;
  delete from public.anggaran_versi where posisi = p_posisi and tahun = p_tahun;
  if not found then raise exception 'Versi RKK TA % posisi % tidak ditemukan.', p_tahun, p_posisi; end if;
  return jsonb_build_object('posisi', p_posisi, 'tahun', p_tahun, 'status', 'dihapus');
end $$;
revoke all on function public.hapus_rkk(date, int) from anon, public;
grant execute on function public.hapus_rkk(date, int) to authenticated, service_role;

-- 3. Perbaikan data RKK TA 2027: SAKTI memecah uraian "Penguji Pembimbing Pendamping Tertutup Disertasi HKI
--    [1 ORG x 8 JDL]" (067.EJ, akun 521213) menjadi dua baris dengan nilai Rp3.200.000 di keduanya, sehingga
--    terhitung dua kali. Gabungkan menjadi satu item; pagu kembali sama dengan SAKTI (Rp49.385.981.000).
do $$
declare v bigint; a bigint; b bigint;
begin
  select id into v from public.anggaran_versi where tahun = 2027 and posisi = date '2026-12-09';
  if v is null then return; end if;
  select x.id, y.id into a, b
    from public.anggaran x join public.anggaran y on y.versi_id = x.versi_id and y.urutan = x.urutan + 1
   where x.versi_id = v and x.sub = '067.EJ' and x.akun = '521213'
     and x.uraian = 'Penguji Pembimbing Pendamping Tertutup Disertasi' and y.uraian = 'HKI [1 ORG x 8 JDL]'
     and x.jumlah = 3200000 and y.jumlah = 3200000;
  if a is not null then
    update public.anggaran set uraian = 'Penguji Pembimbing Pendamping Tertutup Disertasi HKI [1 ORG x 8 JDL]' where id = a;
    delete from public.anggaran where id = b;
    update public.anggaran set urutan = urutan - 1
     where versi_id = v and urutan > (select urutan from public.anggaran where id = a) + 1;
  end if;
  update public.anggaran_versi set
    jumlah_item = (select count(*) from public.anggaran where versi_id = v),
    pagu        = (select coalesce(sum(jumlah), 0) from public.anggaran where versi_id = v),
    revisi_ke   = 0
   where id = v;
end $$;

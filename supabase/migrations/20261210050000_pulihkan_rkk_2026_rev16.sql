-- Pemulihan RKK TA 2026 DIPA – Revisi ke 16 (posisi 9 Des 2026).
-- Versi ini tertimpa unggahan RKK TA 2027 bertanggal posisi sama (celah kunci "posisi saja", sudah ditutup di
-- 20261210020000_rkk_per_tahun). Isinya dibangun ulang dari lembar kerja DIPA Usulan #43 (Revisi 16 yang diinput
-- ke SAKTI, B-534): 1.223 item, Rp51.351.029.000, urutan identik dengan RKK aslinya. DIPA Usulan #48 (Revisi ke 17)
-- ditautkan kembali ke versi ini; lembar kerjanya (termasuk editan Super admin) tidak diubah.
do $$
declare v_id bigint; v_ada int;
begin
  if exists (select 1 from public.anggaran_versi where tahun = 2026 and posisi = date '2026-12-09') then
    raise notice 'RKK TA 2026 posisi 9 Des 2026 sudah ada — pemulihan dilewati.'; return;
  end if;
  select count(*) into v_ada from public.usulan_salinan where usulan_id = 43;
  if v_ada <> 1223 then raise exception 'Salinan DIPA Usulan #43 berisi % baris (diharapkan 1223) — pemulihan dibatalkan.', v_ada; end if;

  insert into public.anggaran_versi (tahun, posisi, nama_file, diunggah_oleh, revisi_ke)
  values (2026, date '2026-12-09', 'RKK DIPA Revisi 16 (dipulihkan dari DIPA Usulan #43)', 'apin@iain-ternate.ac.id', 16)
  returning id into v_id;

  insert into public.anggaran (versi_id, urutan, prog, prog_n, keg, keg_n, kro, kro_n, ro, ro_n, komp, komp_n,
                               sub, sub_n, akun, akun_n, sumber, kategori, unit, judul, judul2, uraian,
                               volume, satuan, harga, jumlah, blokir)
  select v_id, s.urutan, s.prog, s.prog_n, s.keg, s.keg_n, s.kro, s.kro_n, s.ro, s.ro_n, lpad(s.komp, 3, '0'), s.komp_n,
         s.sub, s.sub_n, s.akun, s.akun_n, coalesce(s.sumber, ''), u.kategori, u.unit,
         coalesce(s.judul, ''), coalesce(s.judul2, ''), s.uraian, s.volume, coalesce(s.satuan, ''), s.harga,
         coalesce(s.jumlah, 0), coalesce(s.blokir, false)
    from public.usulan_salinan s
    cross join lateral public.fn_unit(s.kro, s.komp, s.sub, 2026) u
   where s.usulan_id = 43
   order by s.urutan;

  update public.anggaran_versi v set
    jumlah_item      = x.n, pagu = x.p, item_blokir = x.nb, pagu_item_blokir = x.pb
  from (select count(*) n, coalesce(sum(jumlah), 0) p, count(*) filter (where blokir) nb,
               coalesce(sum(jumlah) filter (where blokir), 0) pb
          from public.anggaran where versi_id = v_id) x
  where v.id = v_id;

  -- DIPA Usulan #48 kembali berdasar RKK Revisi 16 TA 2026; baris lembar kerjanya ditautkan ke item basis menurut urutan
  update public.usulan_revisi set versi_id = v_id where id = 48 and tahun = 2026;
  update public.usulan_salinan s set anggaran_id = a.id
    from public.anggaran a
   where s.usulan_id = 48 and s.anggaran_id is not null and a.versi_id = v_id and a.urutan = s.urutan;
end $$;

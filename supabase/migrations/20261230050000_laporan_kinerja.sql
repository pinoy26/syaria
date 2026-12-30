-- Laporan Kinerja Anggaran per Fakultas: data pergerakan pagu dari versi RKK paling awal (pagu awal) sampai versi
-- terakhir (pagu akhir) dalam satu TA, realisasi FA terakhir, blokir terkunci, seri bulanan FA, dan detail yang berubah.
-- Pagu awal otomatis mundur bila RKK revisi lama (mis. DIPA awal) diunggah kemudian.
-- Hanya pimpinan & perencanaan (bukan fakultas/unit). Tidak mengubah data.
create or replace function public.laporan_kinerja(p_tahun int)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_awal bigint; v_akhir bigint; v_fa date; v_fa0 date;
begin
  if not (public.fn_semua() or public.fn_pengelola()) then
    raise exception 'Laporan kinerja anggaran hanya untuk pimpinan dan perencanaan.';
  end if;
  select id into v_awal  from public.anggaran_versi where tahun = p_tahun order by posisi limit 1;
  select id into v_akhir from public.anggaran_versi where tahun = p_tahun order by posisi desc limit 1;
  select max(periode), min(periode) into v_fa, v_fa0 from public.periode where extract(year from periode)::int = p_tahun;
  if v_awal is null then return jsonb_build_object('kosong', true); end if;
  return jsonb_build_object(
    'tahun', p_tahun, 'awal', v_awal, 'akhir', v_akhir, 'fa', v_fa, 'fa_awal', v_fa0,
    'versi', (select jsonb_agg(jsonb_build_object('id', id, 'revisi', revisi_ke, 'posisi', posisi, 'pagu', pagu) order by posisi)
                from public.anggaran_versi where tahun = p_tahun),
    -- pagu per kegiatan (sub komponen) fakultas di setiap versi
    'sub', (select coalesce(jsonb_agg(jsonb_build_object('unit', unit, 'sub', sub, 'nama', nama, 'pagu', pagu)), '[]'::jsonb) from (
              select x.unit, x.sub, max(x.sub_n) nama, jsonb_object_agg(x.versi_id::text, x.p) pagu
                from (select a.versi_id, a.unit, a.sub, max(a.sub_n) sub_n, sum(a.jumlah) p
                        from public.anggaran a join public.anggaran_versi v on v.id = a.versi_id
                       where v.tahun = p_tahun and a.kategori = 'Fakultas' group by 1, 2, 3) x
               group by x.unit, x.sub) s),
    -- realisasi & pagu FA terakhir dan FA paling awal per kegiatan
    'real', (select coalesce(jsonb_agg(jsonb_build_object('unit', unit, 'sub', sub, 'sd', sd, 'pagu', pagu, 'pagu0', pagu0)), '[]'::jsonb) from (
              select coalesce(a.unit, b.unit) unit, coalesce(a.sub, b.sub) sub, coalesce(a.sd, 0) sd, coalesce(a.pagu, 0) pagu, coalesce(b.pagu, 0) pagu0
                from (select unit, sub, sum(sd) sd, sum(pagu) pagu from public.realisasi where periode = v_fa and kategori = 'Fakultas' group by 1, 2) a
                full join (select unit, sub, sum(pagu) pagu from public.realisasi where periode = v_fa0 and kategori = 'Fakultas' group by 1, 2) b
                  on b.unit = a.unit and b.sub = a.sub) r),
    -- blokir (angka terkunci bila ada, selain itu hasil hitung) versi terakhir per kegiatan
    'blokir', (select coalesce(jsonb_agg(jsonb_build_object('unit', a.unit, 'sub', a.sub, 'blokir', b)), '[]'::jsonb) from (
              select a.unit, a.sub, sum(h.blokir) b from public.blokir_item(v_akhir) h join public.anggaran a on a.id = h.anggaran_id
               where a.kategori = 'Fakultas' and h.blokir > 0 group by 1, 2) a),
    -- seri pagu & realisasi per posisi FA per fakultas (grafik)
    'seri', (select coalesce(jsonb_agg(jsonb_build_object('periode', periode, 'unit', unit, 'pagu', pagu, 'sd', sd) order by periode), '[]'::jsonb) from (
              select periode, unit, sum(pagu) pagu, sum(sd) sd from public.realisasi
               where extract(year from periode)::int = p_tahun and kategori = 'Fakultas' group by 1, 2) s),
    -- detail yang berubah antara pagu awal dan pagu akhir (dipasangkan menurut sub komponen, akun, uraian & urutan kemunculan)
    'detail', (select coalesce(jsonb_agg(jsonb_build_object('unit', unit, 'sub', sub, 'akun', akun, 'uraian', uraian, 'awal', awal, 'akhir', akhir)), '[]'::jsonb) from (
              select coalesce(x.unit, y.unit) unit, coalesce(x.sub, y.sub) sub, coalesce(x.akun, y.akun) akun, coalesce(y.uraian, x.uraian) uraian,
                     coalesce(x.jumlah, 0) awal, coalesce(y.jumlah, 0) akhir
                from (select unit, sub, akun, uraian, jumlah, public.fn_norm(uraian) u,
                             row_number() over (partition by unit, sub, akun, public.fn_norm(uraian) order by urutan) o
                        from public.anggaran where versi_id = v_awal and kategori = 'Fakultas') x
                full join (select unit, sub, akun, uraian, jumlah, public.fn_norm(uraian) u,
                             row_number() over (partition by unit, sub, akun, public.fn_norm(uraian) order by urutan) o
                        from public.anggaran where versi_id = v_akhir and kategori = 'Fakultas') y
                  on y.unit = x.unit and y.sub = x.sub and y.akun = x.akun and y.u = x.u and y.o = x.o
               where coalesce(x.jumlah, 0) <> coalesce(y.jumlah, 0)) d)
  );
end $$;
revoke all on function public.laporan_kinerja(int) from anon, public;
grant execute on function public.laporan_kinerja(int) to authenticated;

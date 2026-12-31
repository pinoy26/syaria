-- Riwayat periode blokir per TA (dicatat Admin Utama): nilai blokir yang tidak dapat dibaca dari file SAKTI
-- (RKK hanya memberi tanda *, nilainya dari kuota pusat/FA). Dipakai Laporan Kinerja Anggaran.
create table if not exists public.blokir_periode (
  id bigserial primary key,
  tahun int not null,
  mulai date not null,            -- tanggal pengesahan revisi saat blokir dipasang
  selesai date,                   -- tanggal blokir dibuka (null = masih berlaku)
  nilai bigint not null check (nilai >= 0),
  jenis text not null default 'MANDIRI' check (jenis in ('MANDIRI', 'TERPUSAT')),
  keterangan text not null default '',
  dicatat_oleh text not null default '',
  waktu timestamptz not null default now()
);
alter table public.blokir_periode enable row level security;
drop policy if exists blokir_periode_lihat on public.blokir_periode;
create policy blokir_periode_lihat on public.blokir_periode for select to authenticated using (public.fn_peran() <> '');
grant select on public.blokir_periode to authenticated;

-- TA 2026 (keterangan pengguna 31 Des 2026): blokir PNBP Rp3.200.722.000 sejak Revisi 1 (12 Jan),
-- dibuka seluruhnya pada Revisi 7 (29 Jun); blokir mandiri perjalanan dinas Rp297.748.000 sejak Revisi 13 (23 Okt).
insert into public.blokir_periode (tahun, mulai, selesai, nilai, jenis, keterangan, dicatat_oleh)
select * from (values
  (2026, date '2026-01-12', date '2026-06-29', 3200722000::bigint, 'MANDIRI', 'Blokir PNBP (efisiensi awal tahun) pada 413 detail PNBP (Revisi 1–6); dibuka seluruhnya pada Revisi 7. Bersamaan: pemangkasan RM Rp1.625.614.000 (Rev 1) & penajaman BOPTN Rp272.844.000 (Rev 3) yang mengurangi pagu', 'apin@iain-ternate.ac.id'),
  (2026, date '2026-10-23', null::date, 297748000::bigint, 'MANDIRI', 'Blokir mandiri perjalanan dinas berdasarkan kuota pusat (Revisi 13–18, 66 detail); terkunci', 'apin@iain-ternate.ac.id')
) v(a, b, c, d, e, f, g)
where not exists (select 1 from public.blokir_periode where tahun = 2026);

-- laporan kinerja ikut memuat riwayat periode blokir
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
    'blokir_periode', (select coalesce(jsonb_agg(jsonb_build_object('mulai', mulai, 'selesai', selesai, 'nilai', nilai, 'jenis', jenis, 'keterangan', keterangan) order by mulai), '[]'::jsonb) from public.blokir_periode where tahun = p_tahun),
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
    -- u0/u1 = uraian lengkap (isi kurung memuat volume, mis. [2 ORG x 111 JDL]); v/s/h = volume, satuan, harga satuan
    'detail', (select coalesce(jsonb_agg(jsonb_build_object('unit', unit, 'sub', sub, 'akun', akun, 'uraian', uraian, 'awal', awal, 'akhir', akhir,
                                                            'u0', u0, 'u1', u1, 'v0', v0, 'v1', v1, 's0', s0, 's1', s1, 'h0', h0, 'h1', h1)), '[]'::jsonb) from (
              -- pasangan: 1) uraian lengkap sama (urut kemunculan), 2) sisanya menurut uraian dasar tanpa isi kurung
              with xa as (select id, unit, sub, akun, uraian, jumlah, volume, satuan, harga, urutan, public.fn_norm(uraian) u,
                                 row_number() over (partition by unit, sub, akun, uraian order by urutan) o1
                            from public.anggaran where versi_id = v_awal and kategori = 'Fakultas'),
                   ya as (select id, unit, sub, akun, uraian, jumlah, volume, satuan, harga, urutan, public.fn_norm(uraian) u,
                                 row_number() over (partition by unit, sub, akun, uraian order by urutan) o1
                            from public.anggaran where versi_id = v_akhir and kategori = 'Fakultas'),
                   p1 as (select xa.id xid, ya.id yid from xa join ya on ya.unit = xa.unit and ya.sub = xa.sub and ya.akun = xa.akun and ya.uraian = xa.uraian and ya.o1 = xa.o1),
                   xb as (select xa.*, row_number() over (partition by unit, sub, akun, u order by urutan) o2 from xa where id not in (select xid from p1)),
                   yb as (select ya.*, row_number() over (partition by unit, sub, akun, u order by urutan) o2 from ya where id not in (select yid from p1)),
                   p2 as (select xb.id xid, yb.id yid from xb join yb on yb.unit = xb.unit and yb.sub = xb.sub and yb.akun = xb.akun and yb.u = xb.u and yb.o2 = xb.o2),
                   pas as (select xid, yid from p1 union all select xid, yid from p2
                           union all select id, null from xa where id not in (select xid from p1) and id not in (select xid from p2)
                           union all select null, id from ya where id not in (select yid from p1) and id not in (select yid from p2))
              select coalesce(x.unit, y.unit) unit, coalesce(x.sub, y.sub) sub, coalesce(x.akun, y.akun) akun, coalesce(y.uraian, x.uraian) uraian,
                     coalesce(x.jumlah, 0) awal, coalesce(y.jumlah, 0) akhir, x.uraian u0, y.uraian u1, x.volume v0, y.volume v1,
                     x.satuan s0, y.satuan s1, x.harga h0, y.harga h1
                from pas left join xa x on x.id = pas.xid left join ya y on y.id = pas.yid
               where coalesce(x.jumlah, 0) <> coalesce(y.jumlah, 0)) d)
  );
end $$;
revoke all on function public.laporan_kinerja(int) from anon, public;
grant execute on function public.laporan_kinerja(int) to authenticated;

-- Laporan Kinerja: rincian per revisi DIPA & per bulan realisasi (dimuat saat tombol lihat ditekan).

-- detail anggaran fakultas yang berubah pada satu versi RKK dibanding versi sebelumnya
create or replace function public.laporan_revisi_detail(p_versi bigint, p_unit text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_tahun int; v_pos date; v_prev bigint;
begin
  if not (public.fn_semua() or public.fn_pengelola()) then
    raise exception 'Laporan kinerja anggaran hanya untuk pimpinan dan perencanaan.';
  end if;
  select tahun, posisi into v_tahun, v_pos from public.anggaran_versi where id = p_versi;
  if v_tahun is null then raise exception 'Versi RKK tidak ditemukan.'; end if;
  select id into v_prev from public.anggaran_versi where tahun = v_tahun and posisi < v_pos order by posisi desc limit 1;
  if v_prev is null then return jsonb_build_object('sebelum', null, 'detail', '[]'::jsonb); end if;
  return jsonb_build_object('sebelum', v_prev, 'detail', (
    select coalesce(jsonb_agg(jsonb_build_object('unit', unit, 'sub', sub, 'nama', nama, 'akun', akun, 'uraian', uraian, 'awal', awal, 'akhir', akhir,
                                                 'u0', u0, 'u1', u1, 'v0', v0, 'v1', v1, 's0', s0, 's1', s1, 'h0', h0, 'h1', h1)
                              order by unit, sub, abs(akhir - awal) desc), '[]'::jsonb) from (
      with xa as (select id, unit, sub, sub_n, akun, uraian, jumlah, volume, satuan, harga, urutan, public.fn_norm(uraian) u,
                         row_number() over (partition by unit, sub, akun, uraian order by urutan) o1
                    from public.anggaran where versi_id = v_prev and kategori = 'Fakultas' and (p_unit is null or unit = p_unit)),
           ya as (select id, unit, sub, sub_n, akun, uraian, jumlah, volume, satuan, harga, urutan, public.fn_norm(uraian) u,
                         row_number() over (partition by unit, sub, akun, uraian order by urutan) o1
                    from public.anggaran where versi_id = p_versi and kategori = 'Fakultas' and (p_unit is null or unit = p_unit)),
           p1 as (select xa.id xid, ya.id yid from xa join ya on ya.unit = xa.unit and ya.sub = xa.sub and ya.akun = xa.akun and ya.uraian = xa.uraian and ya.o1 = xa.o1),
           xb as (select xa.*, row_number() over (partition by unit, sub, akun, u order by urutan) o2 from xa where id not in (select xid from p1)),
           yb as (select ya.*, row_number() over (partition by unit, sub, akun, u order by urutan) o2 from ya where id not in (select yid from p1)),
           p2 as (select xb.id xid, yb.id yid from xb join yb on yb.unit = xb.unit and yb.sub = xb.sub and yb.akun = xb.akun and yb.u = xb.u and yb.o2 = xb.o2),
           pas as (select xid, yid from p1 union all select xid, yid from p2
                   union all select id, null from xa where id not in (select xid from p1) and id not in (select xid from p2)
                   union all select null, id from ya where id not in (select yid from p1) and id not in (select yid from p2))
      select coalesce(x.unit, y.unit) unit, coalesce(x.sub, y.sub) sub, coalesce(y.sub_n, x.sub_n) nama, coalesce(x.akun, y.akun) akun,
             coalesce(y.uraian, x.uraian) uraian, coalesce(x.jumlah, 0) awal, coalesce(y.jumlah, 0) akhir,
             x.uraian u0, y.uraian u1, x.volume v0, y.volume v1, x.satuan s0, y.satuan s1, x.harga h0, y.harga h1
        from pas left join xa x on x.id = pas.xid left join ya y on y.id = pas.yid
       where coalesce(x.jumlah, 0) <> coalesce(y.jumlah, 0)) d));
end $$;
revoke all on function public.laporan_revisi_detail(bigint, text) from anon, public;
grant execute on function public.laporan_revisi_detail(bigint, text) to authenticated;

-- realisasi fakultas per kegiatan pada satu posisi (FA biasa, atau realisasi bulanan dengan pagu RKK yang berlaku)
create or replace function public.fn_lk_real(p_tahun int, p_tgl date, p_unit text)
returns table(unit text, sub text, sd bigint, pagu bigint)
language sql stable security definer set search_path = public as $$
  select r.unit, r.sub, sum(r.sd)::bigint, sum(r.pagu)::bigint from public.realisasi r
   where p_tgl is not null and r.periode = p_tgl and r.kategori = 'Fakultas' and (p_unit is null or r.unit = p_unit)
   group by 1, 2
  union all
  -- realisasi bulanan: semua kegiatan di RKK yang berlaku pada tanggal itu + realisasinya
  select coalesce(g.unit, b.unit), coalesce(g.sub, b.sub), coalesce(b.sd, 0)::bigint, coalesce(g.pagu, 0)::bigint
    from (select rb.unit, rb.sub, sum(rb.sd)::bigint sd from public.realisasi_bulanan rb
           where rb.tahun = p_tahun and rb.periode = p_tgl and rb.kategori = 'Fakultas' and (p_unit is null or rb.unit = p_unit)
           group by 1, 2) b
    full join (select a.unit, a.sub, sum(a.jumlah)::bigint pagu from public.anggaran a
                where a.kategori = 'Fakultas' and (p_unit is null or a.unit = p_unit)
                  and a.versi_id = (select v.id from public.anggaran_versi v where v.tahun = p_tahun and v.posisi <= p_tgl order by v.posisi desc limit 1)
                group by 1, 2) g on g.unit = b.unit and g.sub = b.sub
   where p_tgl is not null and not exists (select 1 from public.periode pp where pp.periode = p_tgl)
     and exists (select 1 from public.realisasi_bulanan z where z.tahun = p_tahun and z.periode = p_tgl)
$$;
revoke all on function public.fn_lk_real(int, date, text) from anon, public;

create or replace function public.laporan_realisasi_bulan(p_tahun int, p_periode date, p_sebelum date default null, p_unit text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if not (public.fn_semua() or public.fn_pengelola()) then
    raise exception 'Laporan kinerja anggaran hanya untuk pimpinan dan perencanaan.';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object('unit', k.unit, 'sub', k.sub, 'nama', k.nama, 'pagu', k.pagu, 'sd', k.sd, 'sd0', k.sd0)
                                    order by k.unit, (k.sd - k.sd0) desc), '[]'::jsonb) from (
    select coalesce(a.unit, b.unit) unit, coalesce(a.sub, b.sub) sub, coalesce(a.pagu, 0) pagu, coalesce(a.sd, 0) sd, coalesce(b.sd, 0) sd0,
           (select max(x.sub_n) from public.anggaran x join public.anggaran_versi v on v.id = x.versi_id
             where v.tahun = p_tahun and x.unit = coalesce(a.unit, b.unit) and x.sub = coalesce(a.sub, b.sub)) nama
      from public.fn_lk_real(p_tahun, p_periode, p_unit) a
      full join public.fn_lk_real(p_tahun, p_sebelum, p_unit) b on b.unit = a.unit and b.sub = a.sub) k);
end $$;
revoke all on function public.laporan_realisasi_bulan(int, date, date, text) from anon, public;
grant execute on function public.laporan_realisasi_bulan(int, date, date, text) to authenticated;

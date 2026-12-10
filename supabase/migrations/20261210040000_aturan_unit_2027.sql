-- Aturan unit kerja TA 2027: salinan aturan TA 2026 + kegiatan alih status IAIN → UIN (067.KO, 067.KP)
-- ke Rektorat – Kegiatan Institusi; lalu pemetaan RKK TA 2027 diterapkan ulang. Aturan & data TA 2026 tidak berubah.
insert into public.ref_unit (tahun, kro, komponen, jenis_aturan, kode, kategori, unit, keterangan)
select 2027, kro, komponen, jenis_aturan, kode, kategori, unit, keterangan
  from public.ref_unit where tahun = 2026
   and not exists (select 1 from public.ref_unit where tahun = 2027)
 order by id;

insert into public.ref_unit (tahun, kro, komponen, jenis_aturan, kode, kategori, unit, keterangan)
select 2027, '*', '067', 'KODE_LENGKAP', k, 'Rektorat', 'Kegiatan Institusi', n
  from (values ('KO', 'FGD konversi alih status IAIN menjadi UIN'), ('KP', 'Benchmarking tim alih status IAIN menjadi UIN')) v(k, n)
 where not exists (select 1 from public.ref_unit r where r.tahun = 2027 and r.komponen = '067' and r.jenis_aturan = 'KODE_LENGKAP' and upper(r.kode) = v.k);

update public.anggaran a set kategori = m.kategori, unit = m.unit
  from (select x.id, u.kategori, u.unit
          from public.anggaran x join public.anggaran_versi v on v.id = x.versi_id and v.tahun = 2027
          cross join lateral public.fn_unit(x.kro, x.komp, x.sub, 2027) u) m
 where a.id = m.id
   and (a.kategori is distinct from m.kategori or a.unit is distinct from m.unit);

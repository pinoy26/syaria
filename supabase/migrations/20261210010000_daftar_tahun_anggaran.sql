-- Daftar tahun anggaran yang punya data (RKK/DIPA atau realisasi), untuk pilihan Tahun Anggaran di halaman Masuk.
-- Dapat dibaca sebelum login (anon): hanya angka tahun, tanpa data anggaran.
create or replace function public.daftar_tahun_anggaran()
returns integer[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(t order by t desc), '{}')
    from (select tahun t from public.anggaran_versi
          union select extract(year from periode)::int from public.periode) x;
$$;
grant execute on function public.daftar_tahun_anggaran() to anon, authenticated;

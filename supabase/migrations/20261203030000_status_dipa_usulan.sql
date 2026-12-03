-- Status DIPA Usulan untuk fakultas (yang tidak dapat membaca DIPA Usulan karena RLS):
-- dipakai Status Histori untuk memberi tahu lebih dulu bila DIPA Usulan belum dibentuk atau sudah dikunci.
create or replace function public.status_dipa_usulan(p_tahun integer)
returns jsonb language sql stable security definer set search_path = public as $$
  select case when public.fn_peran() = '' then null else coalesce((
    select jsonb_build_object('ada', true, 'judul', g.judul, 'status', g.status,
                              'dikunci', g.status not in ('draf', 'dikembalikan'), 'versi_id', g.versi_id)
      from public.usulan_revisi g
     where g.tahun = p_tahun and g.gabungan
       and g.versi_id = (select id from public.anggaran_versi where tahun = p_tahun order by posisi desc limit 1)
     order by g.id desc limit 1), jsonb_build_object('ada', false)) end
$$;
grant execute on function public.status_dipa_usulan(integer) to authenticated;

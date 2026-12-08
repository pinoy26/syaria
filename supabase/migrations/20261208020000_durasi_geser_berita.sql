-- Durasi geser (putar) panel berita di dasbor, diatur di Kelola Berita oleh pemegang hak 'berita'.
insert into public.pengaturan (kunci, nilai, keterangan)
values ('BERITA_DURASI', '6', 'Durasi geser panel berita dasbor (detik, 3–60)')
on conflict (kunci) do nothing;

create or replace function public.atur_durasi_berita(p_detik integer)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.fn_hak('berita') then raise exception 'Anda tidak memiliki hak mengelola berita.'; end if;
  if p_detik is null or p_detik < 3 or p_detik > 60 then raise exception 'Durasi geser berita 3–60 detik.'; end if;
  update public.pengaturan set nilai = p_detik::text where kunci = 'BERITA_DURASI';
  return jsonb_build_object('detik', p_detik);
end $$;
grant execute on function public.atur_durasi_berita(integer) to authenticated;

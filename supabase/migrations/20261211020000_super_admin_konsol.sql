-- TAHAP 3 pemisahan Super admin: Super admin TIDAK lagi mengerjakan pekerjaan anggaran (hanya Admin Utama).
-- Super admin tetap: pengaturan sistem di Konsol + membaca seluruh data (baca saja) untuk pratinjau pengaturan.
create or replace function public.fn_pengelola()
returns boolean language sql stable security definer set search_path = public as $$
  select public.fn_peran() = 'UTAMA';
$$;

CREATE OR REPLACE FUNCTION public.fn_hak_pengguna(p_uid uuid, p_hak text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.pengguna g where g.id = p_uid and g.aktif
                   and (g.peran = 'UTAMA' or (g.peran in ('PERENCANAAN', 'KATIM', 'ADMIN') and p_hak = any (g.hak))));
$function$;

CREATE OR REPLACE FUNCTION public.fn_modul_boleh(p_modul text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select auth.uid() is null or public.fn_peran() in ('SUPERADMIN', 'UTAMA') or coalesce((
    select public.fn_peran() = any (m.peran) and not public.fn_peran() = any (m.kunci)
      from public.modul_akses m where m.modul = p_modul and m.tahun = public.fn_tahun_modul(public.fn_ta_sesi())), true);
$function$;

CREATE OR REPLACE FUNCTION public.terapkan_aturan_rkk(p_tahun integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_n int; v_lain int;
begin
  if not (public.fn_superadmin() or public.fn_pengelola() or public.fn_hak('unggah')) then raise exception 'Anda tidak memiliki hak mengelola data.'; end if;
  update public.anggaran a set kategori = m.kategori, unit = m.unit
    from (select x.id, u.kategori, u.unit
            from public.anggaran x join public.anggaran_versi v on v.id = x.versi_id and v.tahun = p_tahun
            cross join lateral public.fn_unit(x.kro, x.komp, x.sub, p_tahun) u) m
   where a.id = m.id and (a.kategori is distinct from m.kategori or a.unit is distinct from m.unit);
  get diagnostics v_n = row_count;
  select count(*) into v_lain from public.anggaran a join public.anggaran_versi v on v.id = a.versi_id
   where v.tahun = p_tahun and a.unit = 'Lainnya';
  return jsonb_build_object('tahun', p_tahun, 'baris', v_n, 'lainnya', v_lain);
end $function$;

CREATE OR REPLACE FUNCTION public.terapkan_ulang_pemetaan(p_periode date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_n int;
begin
  if not (public.fn_superadmin() or public.fn_hak('unggah')) then raise exception 'Anda tidak memiliki hak mengelola data (unggah RKK/realisasi & pemetaan unit).'; end if;
  update public.realisasi r
     set kategori = x.kategori,
         unit     = x.unit,
         sumber   = coalesce(x.sumber, r.sumber)
    from (
      select r2.id, u.kategori, u.unit, s.sumber
        from public.realisasi r2
        cross join lateral public.fn_unit(r2.kro, r2.komp, r2.sub, extract(year from r2.periode)::int) u
        left join public.ref_sumber_dana s
               on s.tahun = public.fn_tahun_pemetaan_sumber(extract(year from r2.periode)::int)
              and s.kunci = r2.prog || '|' || r2.kro || '|' || r2.ro || '|' || r2.sub || '|' || r2.akun
       where p_periode is null or r2.periode = p_periode
    ) x
   where x.id = r.id;
  get diagnostics v_n = row_count;
  return jsonb_build_object('baris', v_n);
end;
$function$;

CREATE OR REPLACE FUNCTION public.salin_aturan_unit(p_dari integer, p_ke integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_n int;
begin
  if not (public.fn_superadmin() or public.fn_hak('unggah')) then raise exception 'Anda tidak memiliki hak mengelola data (unggah RKK/realisasi & pemetaan unit).'; end if;
  if p_ke < 2000 or p_ke > 2100 or p_dari = p_ke then raise exception 'Tahun tujuan tidak valid.'; end if;
  if exists (select 1 from public.ref_unit where tahun = p_ke) then
    raise exception 'Aturan unit kerja tahun % sudah ada.', p_ke;
  end if;
  insert into public.ref_unit (tahun, kro, komponen, jenis_aturan, kode, kategori, unit, keterangan)
  select p_ke, kro, komponen, jenis_aturan, kode, kategori, unit, keterangan
    from public.ref_unit where tahun = p_dari order by id;
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'Tidak ada aturan unit kerja di tahun %.', p_dari; end if;
  return jsonb_build_object('baris', v_n, 'dari', p_dari, 'ke', p_ke);
end;
$function$;

-- Super admin membaca seluruh data (baca saja), pengganti akses baca lewat hak unggah yang dicabut
CREATE OR REPLACE FUNCTION public.fn_semua()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.fn_peran() in ('ADMIN', 'PIMPINAN', 'PERENCANAAN', 'KATIM', 'UTAMA', 'SUPERADMIN');
$function$;

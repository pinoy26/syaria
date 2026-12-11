-- TAHAP 1 pemisahan Super admin: peran baru UTAMA ("Admin Utama") memegang seluruh pekerjaan anggaran di aplikasi utama
-- (persetujuan akhir, DIPA Usulan, ambil alih, Belanja Redesain, blokir, periode, unggah, pencocokan) dan selalu melihat semua fitur.
-- Super admin sementara masih dapat semuanya (fn_pengelola = Super admin ATAU Admin Utama); tahap 3 mengeluarkannya dari aplikasi.
-- Pengaturan sistem (pengguna, Kelola Fitur & Akses, aturan unit kerja, aturan revisi, tutup buku, templat surat) tetap Super admin.
alter table public.pengguna drop constraint if exists pengguna_peran_check;
alter table public.pengguna add constraint pengguna_peran_check check (peran in ('SUPERADMIN', 'UTAMA', 'PERENCANAAN', 'KATIM', 'ADMIN', 'PIMPINAN', 'UNIT'));

create or replace function public.fn_pengelola()
returns boolean language sql stable security definer set search_path = public as $$
  select public.fn_peran() in ('SUPERADMIN', 'UTAMA');
$$;
grant execute on function public.fn_pengelola() to authenticated;

CREATE OR REPLACE FUNCTION public.fn_jaga_periode_usulan()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_nama text;
begin
  if public.fn_pengelola() or public.fn_hak('usulan') or auth.uid() is null then return new; end if;   -- Admin Utama & Admin perencanaan bebas periode
  if tg_op = 'UPDATE' and old.status <> 'draf' then return new; end if;   -- dikembalikan / diproses admin: bebas periode
  if public.fn_periode_terbuka(new.tahun, new.kategori, new.unit) then return new; end if;
  v_nama := coalesce(nullif(new.unit, ''), new.kategori, 'unit Anda');
  if tg_op = 'INSERT' then
    raise exception 'Periode revisi untuk % sedang ditutup. Usulan revisi baru dapat dibentuk saat periode revisi dibuka Admin Utama.', v_nama;
  end if;
  raise exception 'Periode revisi untuk % sedang ditutup. Usulan draf tidak dapat diubah atau dikirim sampai periode revisi dibuka kembali.', v_nama;
end $function$;

CREATE OR REPLACE FUNCTION public.simpan_pengajuan(p_id bigint, p_data jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u record;
  f_perihal text := btrim(coalesce(p_data->>'perihal', ''));
  f_alasan text := btrim(coalesce(p_data->>'alasan', ''));
  f_pn text := btrim(coalesce(p_data->>'pimpinan_nama', ''));
  f_pp text := regexp_replace(coalesce(p_data->>'pimpinan_nip', ''), '\s', '', 'g');
  f_un text := btrim(coalesce(p_data->>'pengusul_nama', ''));
  f_up text := regexp_replace(coalesce(p_data->>'pengusul_nip', ''), '\s', '', 'g');
  f_uj text := btrim(coalesce(p_data->>'pengusul_jabatan', ''));
  f_uh text := btrim(coalesce(p_data->>'pengusul_hp', ''));
begin
  select * into u from public.usulan_revisi where id = p_id and (dibuat_oleh = auth.uid() or public.fn_pengelola());
  if not found then raise exception 'Usulan tidak ditemukan atau bukan milik Anda.'; end if;
  if not u.histori then raise exception 'Usulan ini dibuat dengan formulir lama.'; end if;
  if u.status not in ('draf', 'dikembalikan') then raise exception 'Usulan yang sudah dikirim tidak dapat diubah.'; end if;
  if length(f_perihal) > 300 then raise exception 'Perihal maksimal 300 karakter.'; end if;
  if length(f_alasan) > 5000 then raise exception 'Keterangan maksimal 5.000 karakter.'; end if;
  if greatest(length(f_pn), length(f_un), length(f_uj)) > 150 then raise exception 'Nama dan jabatan maksimal 150 karakter.'; end if;
  if greatest(length(f_pp), length(f_up), length(f_uh)) > 30 then raise exception 'NIP dan nomor HP maksimal 30 karakter.'; end if;
  update public.usulan_revisi
     set perihal = f_perihal, alasan = f_alasan, pimpinan_nama = f_pn, pimpinan_nip = f_pp,
         pengusul_nama = f_un, pengusul_nip = f_up, pengusul_jabatan = f_uj, pengusul_hp = f_uh, diubah_pada = now()
   where id = p_id;
  return jsonb_build_object('id', p_id);
end;
$function$;

CREATE OR REPLACE FUNCTION public.hapus_usulan(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u record;
begin
  select * into u from public.usulan_revisi where id = p_id and (dibuat_oleh = auth.uid() or public.fn_pengelola());
  if not found then raise exception 'Usulan tidak ditemukan atau bukan milik Anda.'; end if;
  if u.gabungan then
    if not public.fn_pengelola() then raise exception 'DIPA Usulan hanya dapat dihapus Admin Utama.'; end if;
    if u.status not in ('draf', 'dikembalikan') then raise exception 'DIPA Usulan yang sudah dikunci tidak dapat dihapus.'; end if;
    if exists (select 1 from public.usulan_revisi x where x.versi_id = u.versi_id and x.histori and not x.gabungan and x.kategori is not null and x.status <> 'selesai') then
      raise exception 'DIPA Usulan tidak dapat dihapus karena sudah ada usulan fakultas pada periode ini.';
    end if;
  elsif u.status not in ('draf', 'dikembalikan') and not public.fn_pengelola() then
    raise exception 'Usulan yang sudah diajukan tidak dapat dihapus.';
  end if;
  delete from public.usulan_revisi where id = p_id;
  return jsonb_build_object('id', p_id, 'status', 'dihapus');
end $function$;

CREATE OR REPLACE FUNCTION public.blokir_item(p_versi_id bigint)
 RETURNS TABLE(anggaran_id bigint, blokir bigint, dari_rkk boolean, manual boolean, realisasi bigint)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with v as (select tahun, posisi from public.anggaran_versi where id = p_versi_id),
  -- FA SEZAMAN: posisi realisasi terakhir selama versi ini berlaku (dari posisinya sampai sebelum versi berikutnya
  -- di tahun yang sama). Versi lama tidak dibandingkan dengan FA terbaru, yang sudah mengikuti DIPA revisi berikutnya.
  nx as (select min(n.posisi) p from public.anggaran_versi n, v where n.tahun = v.tahun and n.posisi > v.posisi),
  per as (select coalesce(
            (select max(p.periode) from public.periode p, v, nx where extract(year from p.periode)::int = v.tahun
               and p.periode >= v.posisi and (nx.p is null or p.periode < nx.p)),
            (select max(p.periode) from public.periode p, v, nx where extract(year from p.periode)::int = v.tahun
               and (nx.p is null or p.periode < nx.p)),
            (select max(p.periode) from public.periode p, v where extract(year from p.periode)::int = v.tahun)) p),
  a as (select x.id, x.urutan, x.prog, x.kro, x.ro, x.sub, x.akun, x.judul, x.judul2, x.uraian, x.jumlah, x.blokir, public.fn_norm(x.uraian) nu,
               row_number() over (partition by x.prog, x.kro, x.ro, x.sub, x.akun, public.fn_norm(x.judul), public.fn_norm(x.judul2), public.fn_norm(x.uraian) order by x.urutan) occ2
          from public.anggaran x where x.versi_id = p_versi_id),
  f0 as (select r.id fid, r.no_item, r.prog, r.kro, r.ro, r.sub, r.akun, public.fn_norm(r.uraian) nu, r.pagu, r.sd
           from public.realisasi r, per where r.periode = per.p),
  -- tahap 1: uraian sama & pagu sama (hanya detail tanpa tanda *)
  a1 as (select a.id, a.prog, a.kro, a.ro, a.sub, a.akun, a.nu, a.jumlah,
                row_number() over (partition by a.prog, a.kro, a.ro, a.sub, a.akun, a.nu, a.jumlah order by a.urutan) o
           from a where not a.blokir),
  f1 as (select f0.fid, f0.prog, f0.kro, f0.ro, f0.sub, f0.akun, f0.nu, f0.pagu,
                row_number() over (partition by f0.prog, f0.kro, f0.ro, f0.sub, f0.akun, f0.nu, f0.pagu order by f0.no_item) o from f0),
  p1 as (select a1.id, f1.fid from a1 join f1 on f1.prog = a1.prog and f1.kro = a1.kro and f1.ro = a1.ro and f1.sub = a1.sub
                                              and f1.akun = a1.akun and f1.nu = a1.nu and f1.pagu = a1.jumlah and f1.o = a1.o),
  -- tahap 2: sisanya menurut urutan
  a2 as (select a.id, a.prog, a.kro, a.ro, a.sub, a.akun, a.nu,
                row_number() over (partition by a.prog, a.kro, a.ro, a.sub, a.akun, a.nu order by a.urutan) o
           from a where not exists (select 1 from p1 where p1.id = a.id)),
  f2 as (select f0.fid, f0.prog, f0.kro, f0.ro, f0.sub, f0.akun, f0.nu,
                row_number() over (partition by f0.prog, f0.kro, f0.ro, f0.sub, f0.akun, f0.nu order by f0.no_item) o
           from f0 where not exists (select 1 from p1 where p1.fid = f0.fid)),
  p2 as (select a2.id, f2.fid from a2 join f2 on f2.prog = a2.prog and f2.kro = a2.kro and f2.ro = a2.ro and f2.sub = a2.sub
                                               and f2.akun = a2.akun and f2.nu = a2.nu and f2.o = a2.o),
  -- tahap 3: sisa yang uraiannya terpotong di salah satu file (nama yang satu = awal nama yang lain, min. 10 huruf)
  --          dan pagunya sama (hanya detail tanpa tanda *)
  a3 as (select a.id, a.prog, a.kro, a.ro, a.sub, a.akun, a.nu, a.jumlah,
                row_number() over (partition by a.prog, a.kro, a.ro, a.sub, a.akun, a.jumlah order by a.urutan) o
           from a where not a.blokir and not exists (select 1 from p1 where p1.id = a.id) and not exists (select 1 from p2 where p2.id = a.id)),
  f3 as (select f0.fid, f0.prog, f0.kro, f0.ro, f0.sub, f0.akun, f0.nu, f0.pagu,
                row_number() over (partition by f0.prog, f0.kro, f0.ro, f0.sub, f0.akun, f0.pagu order by f0.no_item) o
           from f0 where not exists (select 1 from p1 where p1.fid = f0.fid) and not exists (select 1 from p2 where p2.fid = f0.fid)),
  p3 as (select a3.id, f3.fid from a3 join f3 on f3.prog = a3.prog and f3.kro = a3.kro and f3.ro = a3.ro and f3.sub = a3.sub and f3.akun = a3.akun
                                               and f3.pagu = a3.jumlah and f3.o = a3.o
                                               and least(length(a3.nu), length(f3.nu)) >= 10
                                               and (left(a3.nu, length(f3.nu)) = f3.nu or left(f3.nu, length(a3.nu)) = a3.nu)),
  pas as (select id, fid from p1 union all select id, fid from p2 union all select id, fid from p3),
  f as (select pas.id, f0.pagu, f0.sd from pas join f0 on f0.fid = pas.fid),
  ka as (select prog, kro, ro, sub, akun, sum(jumlah) j from a group by 1, 2, 3, 4, 5 having bool_or(blokir)),
  kf as (select prog, kro, ro, sub, akun, sum(pagu) j from f0 group by 1, 2, 3, 4, 5),
  k as (select ka.prog, ka.kro, ka.ro, ka.sub, ka.akun from ka left join kf using (prog, kro, ro, sub, akun) where ka.j > coalesce(kf.j, 0)),
  m as (select b.kunci, b.nilai from public.blokir_manual b, v where b.tahun = v.tahun)
  select a.id,
         (case when a.blokir and k.prog is not null then greatest(0, a.jumlah - coalesce(f.pagu, 0))
               when a.blokir then 0
               else least(coalesce(m.nilai, 0), a.jumlah) end)::bigint,
         a.blokir, (not a.blokir and m.nilai is not null), coalesce(f.sd, 0)::bigint
    from a
    join public.anggaran z on z.id = a.id
    left join f on f.id = a.id
    left join k on k.prog = a.prog and k.kro = a.kro and k.ro = a.ro and k.sub = a.sub and k.akun = a.akun
    left join m on m.kunci = concat_ws('|', a.prog, a.kro, a.ro, a.sub, a.akun, public.fn_norm(a.judul), public.fn_norm(a.judul2), a.nu, a.occ2)
   where public.fn_pengelola() or public.fn_boleh(z.kategori, z.unit);
$function$;

CREATE OR REPLACE FUNCTION public.simpan_usulan(p_id bigint, p_versi_id bigint, p_judul text, p_alasan text, p_baris jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_peran text := public.fn_peran(); v_id bigint; v_versi bigint; v_tahun int; v_status text;
  b jsonb; a record; v_urut int := 0; v_n int; v_kat text; v_unit text; v_aksi text;
  mv numeric; mh numeric; mj bigint;
begin
  if not (v_peran = 'UNIT' or public.fn_hak('usulan')) then raise exception 'Peran Anda tidak dapat membuat usulan revisi.'; end if;
  if coalesce(length(btrim(p_judul)), 0) < 3 then raise exception 'Judul usulan minimal 3 karakter.'; end if;
  if jsonb_typeof(coalesce(p_baris, '[]'::jsonb)) <> 'array' then raise exception 'Format daftar perubahan tidak valid.'; end if;

  if p_id is null then
    select tahun into v_tahun from public.anggaran_versi where id = p_versi_id;
    if not found then raise exception 'Versi RKK basis tidak ditemukan.'; end if;
    insert into public.usulan_revisi (tahun, versi_id, judul, alasan, dibuat_oleh, dibuat_email)
    values (v_tahun, p_versi_id, btrim(p_judul), coalesce(p_alasan, ''), auth.uid(), coalesce((select email from public.pengguna where id = auth.uid()), ''))
    returning id, versi_id into v_id, v_versi;
    perform public.fn_log_usulan(v_id, 'dibuat', '');
  else
    select status, versi_id into v_status, v_versi from public.usulan_revisi
     where id = p_id and (dibuat_oleh = auth.uid() or public.fn_pengelola());
    if not found then raise exception 'Usulan tidak ditemukan atau bukan milik Anda.'; end if;
    if v_status not in ('draf', 'dikembalikan') then raise exception 'Usulan yang sudah diajukan tidak dapat diubah.'; end if;
    update public.usulan_revisi set judul = btrim(p_judul), alasan = coalesce(p_alasan, ''), diubah_pada = now() where id = p_id;
    delete from public.usulan_revisi_baris where usulan_id = p_id;
    v_id := p_id;
  end if;

  for b in select * from jsonb_array_elements(coalesce(p_baris, '[]'::jsonb)) loop
    v_urut := v_urut + 1; v_aksi := b->>'aksi';
    if v_aksi in ('ubah', 'hapus') then
      select * into a from public.anggaran where id = (b->>'anggaran_id')::bigint and versi_id = v_versi;
      if not found then raise exception 'Item basis baris % tidak ditemukan pada RKK usulan.', v_urut; end if;
    elsif v_aksi = 'tambah' then
      select * into a from public.anggaran
       where versi_id = v_versi and prog = b->>'prog' and kro = b->>'kro' and ro = b->>'ro' and sub = b->>'sub' and akun = b->>'akun'
       order by urutan limit 1;
      if not found then raise exception 'Kelompok anggaran baris % tidak ditemukan pada RKK usulan.', v_urut; end if;
      if coalesce(length(btrim(b->>'uraian')), 0) < 2 then raise exception 'Uraian item baru (baris %) wajib diisi.', v_urut; end if;
    else
      raise exception 'Aksi baris % tidak dikenal.', v_urut;
    end if;
    if v_peran = 'UNIT' and not public.fn_boleh(a.kategori, a.unit) then
      raise exception 'Baris % di luar cakupan unit Anda.', v_urut;
    end if;

    mv := nullif(b->>'m_volume', '')::numeric; mh := nullif(b->>'m_harga', '')::numeric;
    if v_aksi = 'hapus' then mj := 0;
    elsif v_aksi = 'ubah' and mv is not distinct from a.volume and mh is not distinct from a.harga then mj := a.jumlah;  -- tak berubah: jumlah RKK apa adanya
    else
      if mv is null or mh is null or mv < 0 or mh < 0 then raise exception 'Volume dan harga satuan baris % wajib diisi (tidak boleh negatif).', v_urut; end if;
      mj := round(mv * mh)::bigint;
    end if;

    insert into public.usulan_revisi_baris (usulan_id, urutan, aksi, anggaran_id, prog, keg, kro, ro, komp, sub, akun, sumber, kategori, unit,
                                            judul, judul2, uraian, s_volume, s_satuan, s_harga, s_jumlah, m_volume, m_satuan, m_harga, m_jumlah, blokir)
    values (v_id, v_urut, v_aksi, case when v_aksi = 'tambah' then null else a.id end,
            a.prog, a.keg, a.kro, a.ro, a.komp, a.sub, a.akun, a.sumber, a.kategori, a.unit,
            case when v_aksi = 'tambah' then coalesce(nullif(btrim(b->>'judul'), ''), a.judul) else a.judul end,
            case when v_aksi = 'tambah' then '' else a.judul2 end,
            case when v_aksi = 'tambah' then btrim(b->>'uraian') else a.uraian end,
            case when v_aksi = 'tambah' then null else a.volume end,
            case when v_aksi = 'tambah' then '' else a.satuan end,
            case when v_aksi = 'tambah' then null else a.harga end,
            case when v_aksi = 'tambah' then 0 else a.jumlah end,
            case when v_aksi = 'hapus' then null else mv end,
            case when v_aksi = 'hapus' then '' else coalesce(nullif(btrim(b->>'m_satuan'), ''), a.satuan) end,
            case when v_aksi = 'hapus' then null else mh end,
            mj,
            case when v_aksi = 'tambah' then false else a.blokir end);
  end loop;

  select count(distinct kategori || '|' || unit), min(kategori), min(unit) into v_n, v_kat, v_unit
    from public.usulan_revisi_baris where usulan_id = v_id;
  update public.usulan_revisi
     set kategori = case when v_n = 1 then v_kat end, unit = case when v_n = 1 then v_unit end,
         lintas_unit = coalesce(v_n, 0) > 1, hasil_periksa = public.periksa_usulan(v_id)
   where id = v_id;
  return jsonb_build_object('id', v_id, 'periksa', (select hasil_periksa from public.usulan_revisi where id = v_id));
end;
$function$;

CREATE OR REPLACE FUNCTION public.realisasi_kelompok(p_versi_id bigint)
 RETURNS TABLE(prog text, kro text, ro text, sub text, akun text, sd bigint)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with v as (select tahun from public.anggaran_versi where id = p_versi_id),
  per as (select max(p.periode) p from public.periode p, v where extract(year from p.periode)::int = v.tahun)
  select r.prog, r.kro, r.ro, r.sub, r.akun, sum(r.sd)::bigint
    from public.realisasi r, per
   where r.periode = per.p and (public.fn_pengelola() or public.fn_boleh(r.kategori, r.unit))
   group by 1, 2, 3, 4, 5;
$function$;

CREATE OR REPLACE FUNCTION public.simpan_salinan(p_id bigint, p_rows jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u record; v_pagu bigint; v_n int; r record; v_unit boolean := public.fn_peran() = 'UNIT';
begin
  select * into u from public.usulan_revisi where id = p_id and (dibuat_oleh = auth.uid() or public.fn_pengelola());
  if not found then raise exception 'Usulan tidak ditemukan atau bukan milik Anda.'; end if;
  if u.pembuat_peran = 'UNIT' and u.dibuat_oleh is distinct from auth.uid() then
    raise exception 'Usulan fakultas hanya dapat diubah oleh fakultas pengusulnya.';
  end if;
  if not u.histori then raise exception 'Usulan ini dibuat dengan formulir lama; ubah lewat formulir usulan.'; end if;
  if u.status not in ('draf', 'dikembalikan') then raise exception 'Usulan yang sudah diajukan tidak dapat diubah.'; end if;
  if jsonb_typeof(coalesce(p_rows, 'null'::jsonb)) <> 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception 'Rincian anggaran usulan tidak boleh kosong.';
  end if;

  drop table if exists pg_temp._salinan;
  create temp table _salinan on commit drop as
  select d.anggaran_id, d.urutan, d.judul, d.judul2, d.uraian, d.volume, d.satuan, d.harga,
         d.prog, d.kro, d.ro, d.komp, btrim(d.sub) sub, btrim(d.sub_n) sub_n, btrim(d.akun) akun, d.sumber, d.blokir
    from jsonb_to_recordset(p_rows) as d(anggaran_id bigint, urutan numeric, judul text, judul2 text, uraian text,
                                         volume numeric, satuan text, harga numeric, prog text, kro text, ro text, komp text,
                                         sub text, sub_n text, akun text, sumber text, blokir boolean);
  drop table if exists pg_temp._basis;
  create temp table _basis on commit drop as
  select * from public.anggaran where versi_id = u.versi_id
     and (u.kategori is null or (kategori = u.kategori and unit is not distinct from u.unit));   -- kategori null = usulan seluruh satker
  -- DIPA Usulan (gabungan): anggaran fakultas tidak dapat diubah Admin Utama; barisnya selalu DIPA asli
  -- (perubahan fakultas masuk saat Selesai & Kunci dari usulan fakultas yang disetujui)
  if u.gabungan then
    -- fakultas yang tidak diambil alih: anggarannya selalu DIPA asli di DIPA Usulan
    drop table if exists pg_temp._kunci_fak;
    create temp table _kunci_fak on commit drop as
    select distinct b.kategori, b.unit from _basis b where b.kategori = 'Fakultas'
       and not exists (select 1 from public.gabungan_alih a where a.usulan_id = p_id and a.kategori = b.kategori and a.unit is not distinct from b.unit);
    if exists (select 1 from _salinan s
                 cross join lateral (select b.kategori, b.unit from _basis b where b.prog = s.prog and b.kro = s.kro and b.ro = s.ro and b.komp = s.komp
                                      order by (b.sub = btrim(s.sub)) desc, b.urutan limit 1) o
                where s.anggaran_id is null and exists (select 1 from _kunci_fak f where f.kategori = o.kategori and f.unit is not distinct from o.unit)) then
      raise exception 'Anggaran fakultas tidak dapat diubah dari DIPA Usulan. Ambil alih anggaran fakultas itu lebih dulu, atau ubah lewat usulan fakultas yang disetujui.';
    end if;
    delete from _salinan s using _basis b, _kunci_fak f where b.id = s.anggaran_id and b.kategori = f.kategori and b.unit is not distinct from f.unit;
    insert into _salinan (anggaran_id, urutan, judul, judul2, uraian, volume, satuan, harga, prog, kro, ro, komp, sub, sub_n, akun, sumber, blokir)
    select b.id, b.urutan, b.judul, b.judul2, b.uraian, b.volume, b.satuan, b.harga, b.prog, b.kro, b.ro, b.komp, b.sub, b.sub_n, b.akun, b.sumber, b.blokir
      from _basis b join _kunci_fak f on f.kategori = b.kategori and f.unit is not distinct from b.unit;
  end if;
  drop table if exists pg_temp._real;
  create temp table _real on commit drop as
  select z.prog, z.kro, z.ro, z.sub, z.akun, sum(z.sd)::bigint sd from public.realisasi z
   where z.periode = (select max(periode) from public.periode where extract(year from periode)::int = u.tahun)
   group by 1, 2, 3, 4, 5;

  -- keutuhan baris
  if exists (select 1 from _salinan where urutan is null) then raise exception 'Urutan baris tidak lengkap. Muat ulang halaman.'; end if;
  select anggaran_id into r from _salinan where anggaran_id is not null group by anggaran_id having count(*) > 1 limit 1;
  if found then raise exception 'Item DIPA tercatat ganda pada salinan. Muat ulang halaman.'; end if;
  if exists (select 1 from _salinan s where s.anggaran_id is not null and not exists (select 1 from _basis b where b.id = s.anggaran_id)) then
    raise exception 'Ada item yang bukan berasal dari DIPA basis unit ini.';
  end if;
  if exists (select 1 from _salinan where length(btrim(coalesce(uraian, ''))) < 2) then
    raise exception 'Uraian setiap detail wajib diisi (minimal 2 karakter).';
  end if;
  for r in select s.uraian from _salinan s left join _basis b on b.id = s.anggaran_id
            where (b.id is null or s.volume is distinct from b.volume or s.harga is distinct from b.harga)
              and (s.volume is null or s.harga is null or s.volume < 0 or s.harga < 0) limit 1 loop
    raise exception 'Volume dan harga satuan "%" wajib diisi dan tidak boleh negatif.', r.uraian;
  end loop;

  -- struktur: tetap di komponen milik unit; sub komponen & akun boleh berubah dengan syarat
  for r in select s.uraian from _salinan s join _basis b on b.id = s.anggaran_id
            where s.prog is distinct from b.prog or s.kro is distinct from b.kro or s.ro is distinct from b.ro or s.komp is distinct from b.komp limit 1 loop
    raise exception 'Item "%" tidak dapat dipindah ke komponen lain.', r.uraian;
  end loop;
  for r in select s.uraian from _salinan s where s.anggaran_id is null and not exists (
             select 1 from _basis b where b.prog = s.prog and b.kro = s.kro and b.ro = s.ro and b.komp = s.komp) limit 1 loop
    raise exception 'Detail baru "%" tidak berada di komponen milik unit ini.', r.uraian;
  end loop;
  for r in select distinct s.sub from _salinan s
            where left(coalesce(s.sub, ''), length(coalesce(s.komp, '')) + 1) <> coalesce(s.komp, '') || '.'
               or substr(coalesce(s.sub, ''), length(coalesce(s.komp, '')) + 2) !~ '^[A-Z0-9]{1,4}$' limit 1 loop
    raise exception 'Kode sub komponen "%" tidak valid (1–4 huruf kapital/angka, mis. AA).', r.sub;
  end loop;
  if exists (select 1 from _salinan where length(coalesce(sub_n, '')) < 3) then
    raise exception 'Uraian sub komponen wajib diisi (minimal 3 karakter).';
  end if;
  for r in select distinct s.sub from _salinan s
            where not exists (select 1 from _basis b where b.prog = s.prog and b.kro = s.kro and b.ro = s.ro and b.sub = s.sub)
              and exists (select 1 from public.anggaran x where x.versi_id = u.versi_id and x.prog = s.prog and x.kro = s.kro and x.ro = s.ro and x.sub = s.sub) limit 1 loop
    raise exception 'Kode sub komponen % sudah dipakai unit lain di DIPA.', r.sub;
  end loop;
  for r in select distinct s.akun from _salinan s where not exists (select 1 from public.ref_akun a where a.kode = s.akun and length(a.kode) = 6) limit 1 loop
    raise exception 'Akun % tidak ada di Bagan Akun Standar.', r.akun;
  end loop;
  if v_unit and exists (select 1 from _salinan s left join _basis b on b.id = s.anggaran_id
                         where left(s.akun, 2) = '51' and (b.id is null or b.akun <> s.akun)) then
    raise exception 'Akun 51 (Belanja Pegawai) dikunci untuk fakultas/unit.';
  end if;
  for r in select s.uraian from _salinan s join _basis b on b.id = s.anggaran_id
            where s.sumber is not null and s.sumber <> b.sumber limit 1 loop
    raise exception 'Sumber dana item "%" tidak dapat diubah.', r.uraian;
  end loop;
  for r in select s.uraian from _salinan s where s.anggaran_id is null and not exists (select 1 from _basis b where b.sumber = coalesce(s.sumber, '')) limit 1 loop
    raise exception 'Sumber dana detail baru "%" tidak dikenal.', r.uraian;
  end loop;
  -- sub komponen lama yang diubah (kode/uraian) harus belum ada realisasinya
  for r in select b.sub, b.sub_n, coalesce(sum(x.sd), 0)::bigint sd
             from (select distinct b.prog, b.kro, b.ro, b.sub, b.sub_n from _salinan s join _basis b on b.id = s.anggaran_id
                    where s.sub <> b.sub or s.sub_n is distinct from b.sub_n) b
             left join _real x on x.prog = b.prog and x.kro = b.kro and x.ro = b.ro and x.sub = b.sub
            group by 1, 2 having coalesce(sum(x.sd), 0) > 0 limit 1 loop
    raise exception 'Sub komponen % sudah memiliki realisasi Rp %; kode dan uraiannya tidak dapat diubah.', r.sub, public.fn_rp(r.sd);
  end loop;
  -- akun lama yang diganti harus belum ada realisasinya di sub komponen itu
  for r in select b.sub, b.akun, coalesce(x.sd, 0) sd
             from (select distinct b.prog, b.kro, b.ro, b.sub, b.akun from _salinan s join _basis b on b.id = s.anggaran_id where s.akun <> b.akun) b
             left join _real x on x.prog = b.prog and x.kro = b.kro and x.ro = b.ro and x.sub = b.sub and x.akun = b.akun
            where coalesce(x.sd, 0) > 0 limit 1 loop
    raise exception 'Akun % di sub komponen % sudah memiliki realisasi Rp %; akun tidak dapat diganti.', r.akun, r.sub, public.fn_rp(r.sd);
  end loop;

  -- tanda blokir (*) per detail: hanya Admin Utama / Admin perencanaan yang boleh memasang atau membuka
  if v_unit and exists (select 1 from _salinan s left join _basis b on b.id = s.anggaran_id
                         where coalesce(s.blokir, b.blokir, false) is distinct from coalesce(b.blokir, false)) then
    raise exception 'Tanda blokir (*) hanya dapat diubah Admin perencanaan.';
  end if;

  -- blokir per item: bagian yang diblokir tidak boleh digeser, dipindah, atau dihapus
  drop table if exists pg_temp._blokir;
  create temp table _blokir on commit drop as
  select k.* from public.blokir_item(u.versi_id) k join _basis b on b.id = k.anggaran_id where k.blokir > 0;
  for r in select b.uraian, k.blokir from _blokir k join _basis b on b.id = k.anggaran_id
            where not exists (select 1 from _salinan s where s.anggaran_id = k.anggaran_id) limit 1 loop
    raise exception 'Item "%" memiliki blokir Rp % dan tidak dapat dihapus.', r.uraian, public.fn_rp(r.blokir);
  end loop;
  for r in select b.uraian from _salinan s join _basis b on b.id = s.anggaran_id join _blokir k on k.anggaran_id = b.id
            where public.fn_norm(s.uraian) <> public.fn_norm(b.uraian) or   -- rincian volume [..] boleh diubah, nama detail tidak
                  coalesce(btrim(s.judul), '') <> b.judul or coalesce(btrim(s.judul2), '') <> b.judul2
               or s.sub <> b.sub or s.akun <> b.akun limit 1 loop
    raise exception 'Item berblokir "%": nama detail, header, sub komponen dan akun tidak dapat diubah (yang boleh diubah hanya rincian volume dalam [ ], volume, satuan dan harga).', r.uraian;
  end loop;
  for r in select b.uraian, b.jumlah, k.blokir, k.realisasi,
                  case when s.volume is not distinct from b.volume and s.harga is not distinct from b.harga then b.jumlah
                       else round(coalesce(s.volume, 0) * coalesce(s.harga, 0))::bigint end baru
             from _salinan s join _basis b on b.id = s.anggaran_id join _blokir k on k.anggaran_id = b.id loop
    if r.blokir >= r.jumlah and r.baru <> r.jumlah then
      raise exception 'Item "%" diblokir penuh (Rp %) dan tidak dapat diubah.', r.uraian, public.fn_rp(r.blokir);
    elsif r.baru < r.blokir + r.realisasi then
      raise exception 'Jumlah "%" minimal Rp % (blokir Rp % + realisasi Rp %).', r.uraian, public.fn_rp(r.blokir + r.realisasi), public.fn_rp(r.blokir), public.fn_rp(r.realisasi);
    end if;
  end loop;

  -- detail yang sudah terealisasi (tanpa blokir; item berblokir sudah dijaga di atas):
  -- tidak boleh dihapus/dipindah dan jumlah menjadi tidak boleh di bawah realisasinya
  drop table if exists pg_temp._real;
  create temp table _real on commit drop as
  select k.anggaran_id, k.realisasi from public.blokir_item(u.versi_id) k join _basis b on b.id = k.anggaran_id where k.realisasi > 0 and k.blokir = 0;
  for r in select b.uraian, x.realisasi from _real x join _basis b on b.id = x.anggaran_id
            where not exists (select 1 from _salinan s where s.anggaran_id = b.id) limit 1 loop
    raise exception 'Detail "%" sudah terealisasi Rp % dan tidak dapat dihapus.', r.uraian, public.fn_rp(r.realisasi);
  end loop;
  for r in select b.uraian, x.realisasi,
                  case when s.volume is not distinct from b.volume and s.harga is not distinct from b.harga then b.jumlah
                       else round(s.volume * s.harga)::bigint end baru, b.jumlah semula
             from _salinan s join _basis b on b.id = s.anggaran_id join _real x on x.anggaran_id = b.id loop
    if r.baru < r.realisasi and r.baru < r.semula then   -- hanya bila diturunkan (detail yang sejak DIPA sudah melebihi pagu tidak menghalangi)
      raise exception 'Jumlah "%" menjadi Rp %, di bawah realisasinya Rp %. Detail yang sudah terealisasi tidak boleh lebih kecil dari realisasinya.', r.uraian, public.fn_rp(r.baru), public.fn_rp(r.realisasi);
    end if;
  end loop;

  -- salinan baru: program s.d. komponen dari DIPA basis; sub komponen & akun dari salinan
  delete from public.usulan_salinan where usulan_id = p_id;
  insert into public.usulan_salinan (usulan_id, anggaran_id, urutan, prog, prog_n, keg, keg_n, kro, kro_n, ro, ro_n, komp, komp_n,
                                     sub, sub_n, akun, akun_n, sumber, kategori, unit, judul, judul2, uraian, volume, satuan, harga, jumlah, blokir)
  select p_id, s.anggaran_id, s.urutan, k.prog, k.prog_n, k.keg, k.keg_n, k.kro, k.kro_n, k.ro, k.ro_n, k.komp, k.komp_n,
         s.sub, s.sub_n, s.akun, coalesce(nullif(ra.nama, ''), k.akun_n), case when a.id is not null then a.sumber else s.sumber end,
         k.kategori, k.unit,
         coalesce(btrim(s.judul), ''), coalesce(btrim(s.judul2), ''), btrim(s.uraian), s.volume, coalesce(btrim(s.satuan), ''), s.harga,
         case when a.id is not null and s.volume is not distinct from a.volume and s.harga is not distinct from a.harga then a.jumlah
              else round(s.volume * s.harga)::bigint end,
         coalesce(s.blokir, a.blokir, false)
    from _salinan s
    left join _basis a on a.id = s.anggaran_id
    left join public.ref_akun ra on ra.kode = s.akun
    cross join lateral (select * from _basis b
                         where (a.id is not null and b.id = a.id)
                            or (a.id is null and b.prog = s.prog and b.kro = s.kro and b.ro = s.ro and b.komp = s.komp)
                         order by (b.sub = s.sub) desc, b.urutan limit 1) k;   -- detail baru ikut unit pemilik sub komponennya

  -- baris semula → menjadi; item yang pindah sub komponen/akun = hapus (lama) + tambah (baru)
  delete from public.usulan_revisi_baris where usulan_id = p_id;
  insert into public.usulan_revisi_baris (usulan_id, urutan, aksi, anggaran_id, prog, keg, kro, ro, komp, sub, akun, sumber, kategori, unit,
                                          judul, judul2, uraian, s_volume, s_satuan, s_harga, s_jumlah, m_volume, m_satuan, m_harga, m_jumlah, blokir, m_blokir)
  select p_id, row_number() over (order by x.ur, x.aksi), x.aksi, x.aid, x.prog, x.keg, x.kro, x.ro, x.komp, x.sub, x.akun, x.sumber, x.kategori, x.unit,
         x.judul, x.judul2, x.uraian, x.sv, x.ss, x.sh, x.sj, x.mv, x.ms, x.mh, x.mj, x.blokir, x.mblokir
    from (
      select s.urutan ur, 'ubah' aksi, b.id aid, s.prog, s.keg, s.kro, s.ro, s.komp, s.sub, s.akun, s.sumber, s.kategori, s.unit, s.judul, s.judul2, s.uraian,
             b.volume sv, b.satuan ss, b.harga sh, b.jumlah sj, s.volume mv, s.satuan ms, s.harga mh, s.jumlah mj, b.blokir, s.blokir mblokir
        from public.usulan_salinan s join _basis b on b.id = s.anggaran_id
       where s.usulan_id = p_id and s.sub = b.sub and s.akun = b.akun
         and (s.volume is distinct from b.volume or s.harga is distinct from b.harga or s.satuan <> b.satuan or s.uraian <> b.uraian
              or s.judul <> b.judul or s.judul2 <> b.judul2 or s.jumlah <> b.jumlah or s.sub_n is distinct from b.sub_n
              or s.blokir is distinct from b.blokir)
      union all
      select s.urutan, 'tambah', null, s.prog, s.keg, s.kro, s.ro, s.komp, s.sub, s.akun, s.sumber, s.kategori, s.unit, s.judul, s.judul2, s.uraian,
             null, '', null, 0, s.volume, s.satuan, s.harga, s.jumlah, false, s.blokir
        from public.usulan_salinan s left join _basis b on b.id = s.anggaran_id
       where s.usulan_id = p_id and (s.anggaran_id is null or s.sub <> b.sub or s.akun <> b.akun)
      union all
      select b.urutan, 'hapus', b.id, b.prog, b.keg, b.kro, b.ro, b.komp, b.sub, b.akun, b.sumber, b.kategori, b.unit, b.judul, b.judul2, b.uraian,
             b.volume, b.satuan, b.harga, b.jumlah, null, '', null, 0, b.blokir, null
        from _basis b
       where not exists (select 1 from public.usulan_salinan s where s.usulan_id = p_id and s.anggaran_id = b.id and s.sub = b.sub and s.akun = b.akun)
    ) x;
  get diagnostics v_n = row_count;

  select coalesce(sum(jumlah), 0) into v_pagu from public.usulan_salinan where usulan_id = p_id;
  update public.usulan_revisi set pagu_usulan = v_pagu, diubah_pada = now(), hasil_periksa = public.periksa_usulan(p_id) where id = p_id;
  return jsonb_build_object('id', p_id, 'pagu', v_pagu, 'selisih', v_pagu - u.pagu_awal, 'perubahan', v_n,
                            'periksa', (select hasil_periksa from public.usulan_revisi where id = p_id));
end;
$function$;

CREATE OR REPLACE FUNCTION public.kirim_usulan(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u record; v_akhir record; v_wajib boolean; h jsonb; j text[]; v_kurang text[] := '{}'; x text; v_tahap text; v_at jsonb;
begin
  select * into u from public.usulan_revisi where id = p_id and (dibuat_oleh = auth.uid() or public.fn_pengelola());
  if not found then raise exception 'Usulan tidak ditemukan atau bukan milik Anda.'; end if;
  if not u.histori then raise exception 'Usulan ini dibuat dengan formulir lama; ajukan lewat formulir usulan.'; end if;
  if u.status not in ('draf', 'dikembalikan') then raise exception 'Usulan ini sudah dikirim.'; end if;
  if u.gabungan then raise exception 'DIPA Usulan diselesaikan dengan tombol Selesai & Kunci, bukan dikirim.'; end if;
  if u.pembuat_peran = 'UNIT' and u.kategori is not null and not exists (
       select 1 from public.usulan_revisi g where g.tahun = u.tahun and g.gabungan and g.versi_id = u.versi_id and g.status in ('draf', 'dikembalikan')) then
    raise exception 'DIPA Usulan periode ini belum dibentuk atau sudah dikunci Admin Utama, sehingga usulan ini tidak dapat ikut putaran revisi ini.';
  end if;

  select id, revisi_ke into v_akhir from public.anggaran_versi where tahun = u.tahun order by posisi desc limit 1;
  if v_akhir.id is distinct from u.versi_id then
    v_kurang := v_kurang || format('DIPA sudah diperbarui menjadi DIPA – Revisi ke %s. Batalkan usulan ini, lalu bentuk ulang dari Status Histori.', coalesce(v_akhir.revisi_ke::text, '?'));
  end if;

  v_wajib := public.fn_wajib_surat(u.pembuat_peran);
  if length(u.alasan) < 10 then v_kurang := v_kurang || 'Keterangan / alasan revisi wajib diisi (minimal 10 karakter).'::text; end if;
  if v_wajib then
  if length(u.perihal) < 5 then v_kurang := v_kurang || 'Perihal surat usulan wajib diisi.'::text; end if;
  if length(u.pimpinan_nama) < 3 then v_kurang := v_kurang || 'Nama pimpinan unit (Dekan) wajib diisi.'::text; end if;
  if u.pimpinan_nip !~ '^[0-9]{18}$' then v_kurang := v_kurang || 'NIP pimpinan unit harus 18 digit angka.'::text; end if;
  if length(u.pengusul_nama) < 3 then v_kurang := v_kurang || 'Nama pengusul wajib diisi.'::text; end if;
  if u.pengusul_nip <> '' and u.pengusul_nip !~ '^[0-9]{18}$' then v_kurang := v_kurang || 'NIP pengusul harus 18 digit angka (kosongkan bila tidak ada).'::text; end if;
  if length(u.pengusul_jabatan) < 3 then v_kurang := v_kurang || 'Jabatan pengusul wajib diisi.'::text; end if;
  if u.pengusul_hp !~ '^\+?[0-9][0-9 -]{7,19}$' then v_kurang := v_kurang || 'Nomor HP pengusul belum benar.'::text; end if;
  if u.surat_path = '' or not exists (select 1 from storage.objects where bucket_id = 'usulan' and name = u.surat_path) then
    v_kurang := v_kurang || 'Surat usulan bertanda tangan Dekan (PDF) wajib diunggah.'::text;
  end if;
  end if;
  if u.pendukung_path <> '' and not exists (select 1 from storage.objects where bucket_id = 'usulan' and name = u.pendukung_path) then
    v_kurang := v_kurang || 'Berkas dokumen pendukung tidak ditemukan. Unggah ulang atau hapus.'::text;
  end if;
  -- TOR/KAK: wajib untuk kegiatan baru (sub komponen baru) pada usulan fakultas/unit
  if v_wajib and public.fn_kegiatan_baru(p_id) and (u.tor_path = '' or not exists (select 1 from storage.objects where bucket_id = 'usulan' and name = u.tor_path)) then
    v_kurang := v_kurang || ('TOR/KAK (PDF) wajib diunggah karena usulan memuat kegiatan baru: ' || public.fn_kegiatan_baru_daftar(p_id) || '.')::text;
  end if;
  if u.tor_path <> '' and not exists (select 1 from storage.objects where bucket_id = 'usulan' and name = u.tor_path) then
    v_kurang := v_kurang || 'Berkas TOR/KAK tidak ditemukan. Unggah ulang atau hapus.'::text;
  end if;

  -- aturan yang berlaku saat dikirim disimpan bersama usulan
  select jsonb_object_agg(kode, tingkat) into v_at from public.aturan_revisi;
  update public.usulan_revisi set aturan = v_at, izin_dibatasi = null where id = p_id;
  h := public.periksa_usulan(p_id);
  for x in select jsonb_array_elements_text(h->'tolak') loop v_kurang := v_kurang || x; end loop;
  if jsonb_array_length(h->'dibatasi') > 0 and length(u.alasan) < 30 then
    v_kurang := v_kurang || 'Usulan memuat pergeseran yang dibatasi: jelaskan alasannya pada Keterangan / alasan revisi (minimal 30 karakter) untuk pertimbangan izin Ketua Tim.'::text;
  end if;

  if array_length(v_kurang, 1) > 0 then
    update public.usulan_revisi set hasil_periksa = h, aturan = null where id = p_id;
    return jsonb_build_object('ok', false, 'kurang', to_jsonb(v_kurang), 'periksa', h);
  end if;

  v_tahap := case when u.pembuat_peran = 'UNIT' then public.fn_tahap_berikut(null) else 'PERIKSA' end;
  j := public.jenis_usulan(p_id);
  update public.usulan_revisi
     set status = 'diajukan', tahap = v_tahap, tahap_sejak = now(), diverifikasi_oleh = '',
         perlu_telaah = jsonb_array_length(h->'telaah') > 0 or jsonb_array_length(h->'dibatasi') > 0, hasil_periksa = h,
         jenis_revisi = j, diajukan_pada = now(), diubah_pada = now()
   where id = p_id;
  perform public.fn_log_usulan(p_id, 'diajukan', 'Approve & Kirim → ' || public.fn_nama_tahap(v_tahap) ||
    case when jsonb_array_length(h->'dibatasi') > 0 then ' · memuat pergeseran dibatasi' else '' end);
  return jsonb_build_object('ok', true, 'id', p_id, 'status', 'diajukan', 'tahap', v_tahap, 'jenis', to_jsonb(j), 'periksa', h);
end $function$;

CREATE OR REPLACE FUNCTION public.ajukan_usulan(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_status text; v_histori boolean; h jsonb; v_msg text;
begin
  select status, histori into v_status, v_histori from public.usulan_revisi where id = p_id and (dibuat_oleh = auth.uid() or public.fn_pengelola());
  if not found then raise exception 'Usulan tidak ditemukan atau bukan milik Anda.'; end if;
  if v_histori then raise exception 'Kirim usulan ini lewat tombol Lanjut & Kirim di tab Pengajuan Revisi.'; end if;
  if v_status not in ('draf', 'dikembalikan') then raise exception 'Usulan ini sudah diajukan.'; end if;
  h := public.periksa_usulan(p_id);
  if jsonb_array_length(h->'tolak') > 0 then
    select string_agg(x, ' ') into v_msg from jsonb_array_elements_text(h->'tolak') x;
    raise exception 'Usulan belum dapat diajukan. %', v_msg;
  end if;
  update public.usulan_revisi set status = 'diajukan', perlu_telaah = jsonb_array_length(h->'telaah') > 0, hasil_periksa = h, diajukan_pada = now(), diubah_pada = now() where id = p_id;
  perform public.fn_log_usulan(p_id, 'diajukan', case when jsonb_array_length(h->'telaah') > 0 then 'Perlu telaah' else '' end);
  return jsonb_build_object('id', p_id, 'status', 'diajukan', 'periksa', h);
end;
$function$;

CREATE OR REPLACE FUNCTION public.atur_lampiran(p_id bigint, p_jenis text, p_path text, p_nama text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u record; o record; v_lama text; v_ukuran bigint; v_tipe text; v_batas bigint;
begin
  select * into u from public.usulan_revisi where id = p_id and (dibuat_oleh = auth.uid() or public.fn_pengelola());
  if not found then raise exception 'Usulan tidak ditemukan atau bukan milik Anda.'; end if;
  if not u.histori then raise exception 'Usulan ini dibuat dengan formulir lama.'; end if;
  if u.status not in ('draf', 'dikembalikan') then raise exception 'Lampiran usulan yang sudah dikirim tidak dapat diubah.'; end if;
  if p_jenis not in ('surat', 'pendukung', 'tor') then raise exception 'Jenis lampiran tidak dikenal.'; end if;
  v_lama := case p_jenis when 'surat' then u.surat_path when 'tor' then u.tor_path else u.pendukung_path end;

  if coalesce(p_path, '') = '' then
    if p_jenis = 'surat' then update public.usulan_revisi set surat_path = '', surat_nama = '', surat_ukuran = 0, diubah_pada = now() where id = p_id;
    elsif p_jenis = 'tor' then update public.usulan_revisi set tor_path = '', tor_nama = '', tor_ukuran = 0, diubah_pada = now() where id = p_id;
    else update public.usulan_revisi set pendukung_path = '', pendukung_nama = '', pendukung_ukuran = 0, diubah_pada = now() where id = p_id; end if;
    return jsonb_build_object('id', p_id, 'lama', v_lama);
  end if;

  if split_part(p_path, '/', 1) <> p_id::text then raise exception 'Lokasi berkas tidak sesuai usulan.'; end if;
  select * into o from storage.objects where bucket_id = 'usulan' and name = p_path;
  if not found then raise exception 'Berkas belum terunggah. Coba unggah lagi.'; end if;
  v_ukuran := coalesce((o.metadata->>'size')::bigint, 0);
  v_tipe := lower(coalesce(o.metadata->>'mimetype', ''));
  v_batas := case when p_jenis = 'pendukung' then 20971520 else 10485760 end;
  if v_ukuran > v_batas then raise exception 'Ukuran berkas % melebihi batas % MB.', p_nama, v_batas / 1048576; end if;
  if p_jenis = 'surat' and v_tipe <> 'application/pdf' then raise exception 'Surat usulan harus berformat PDF.'; end if;
  if p_jenis = 'tor' and v_tipe <> 'application/pdf' then raise exception 'TOR/KAK harus berformat PDF.'; end if;
  if p_jenis = 'pendukung' and v_tipe not in ('application/pdf', 'application/zip', 'application/x-zip-compressed') then
    raise exception 'Dokumen pendukung harus berformat PDF atau ZIP.';
  end if;

  if p_jenis = 'surat' then
    update public.usulan_revisi set surat_path = p_path, surat_nama = left(coalesce(p_nama, ''), 200), surat_ukuran = v_ukuran, diubah_pada = now() where id = p_id;
  elsif p_jenis = 'tor' then
    update public.usulan_revisi set tor_path = p_path, tor_nama = left(coalesce(p_nama, ''), 200), tor_ukuran = v_ukuran, diubah_pada = now() where id = p_id;
  else
    update public.usulan_revisi set pendukung_path = p_path, pendukung_nama = left(coalesce(p_nama, ''), 200), pendukung_ukuran = v_ukuran, diubah_pada = now() where id = p_id;
  end if;
  return jsonb_build_object('id', p_id, 'lama', case when v_lama <> p_path then v_lama else '' end, 'ukuran', v_ukuran);
end $function$;

CREATE OR REPLACE FUNCTION public.proses_usulan(p_id bigint, p_aksi text, p_catatan text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u record; h jsonb; v_baru text; v_tahap text; v_cat text := coalesce(btrim(p_catatan), ''); v_sa boolean := public.fn_pengelola();
        v_op boolean; v_email text;
begin
  select * into u from public.usulan_revisi where id = p_id for update;
  if not found then raise exception 'Usulan tidak ditemukan.'; end if;
  v_tahap := case when u.status = 'diajukan' then coalesce(u.tahap, 'PERIKSA') end;
  v_op := public.fn_hak('periksa') and public.fn_cakupan_periksa(auth.uid(), u.kategori, u.unit);
  select email into v_email from public.pengguna where id = auth.uid();

  if p_aksi in ('verifikasi', 'setujui') then
    if u.status <> 'diajukan' or v_tahap not in ('PERIKSA', 'VERIF') then
      raise exception 'Usulan ini belum sampai tahap pemeriksaan (sedang di meja %).', public.fn_nama_tahap(v_tahap);
    end if;
    h := public.periksa_usulan(p_id);
    if jsonb_array_length(h->'tolak') > 0 then raise exception 'Usulan tidak lagi memenuhi aturan: %', (select string_agg(x, ' ') from jsonb_array_elements_text(h->'tolak') x); end if;
    if jsonb_array_length(h->'dibatasi') > 0 and u.izin_dibatasi is null then
      raise exception 'Usulan memuat pergeseran yang dibatasi tanpa izin Ketua Tim. Kembalikan ke fakultas.';
    end if;
  end if;

  if p_aksi = 'verifikasi' then
    if not v_op then raise exception 'Anda belum diizinkan Admin Utama memeriksa usulan unit ini.'; end if;
    if v_tahap <> 'PERIKSA' then raise exception 'Usulan ini sudah diverifikasi.'; end if;
    update public.usulan_revisi set tahap = 'VERIF', tahap_sejak = now(), diverifikasi_oleh = coalesce(v_email, ''), hasil_periksa = h, diubah_pada = now() where id = p_id;
    perform public.fn_log_usulan(p_id, 'diverifikasi', v_cat);
    return jsonb_build_object('id', p_id, 'status', 'diajukan', 'tahap', 'VERIF');
  elsif p_aksi = 'setujui' then
    if not v_sa then raise exception 'Persetujuan usulan revisi hanya oleh Admin Utama.'; end if;
    v_baru := 'disetujui';
    if u.dibuat_oleh = auth.uid() then v_cat := 'Divalidasi oleh pembuat usulan' || case when v_cat <> '' then ' — ' || v_cat else '' end; end if;
  elsif p_aksi = 'kembalikan' then
    if length(v_cat) < 3 then raise exception 'Catatan perbaikan wajib diisi saat mengembalikan usulan.'; end if;
    if u.status = 'disetujui' then
      if not v_sa then raise exception 'Membatalkan persetujuan hanya oleh Admin Utama.'; end if;
      v_cat := 'Persetujuan dibatalkan — ' || v_cat;
    elsif u.status = 'diajukan' and v_tahap in ('PERIKSA', 'VERIF') then
      if not (v_sa or (v_op and v_tahap = 'PERIKSA')) then raise exception 'Anda tidak berhak mengembalikan usulan ini.'; end if;
      v_cat := 'Un-approve (' || case when v_sa then 'Admin Utama' else 'operator' end || ') — ' || v_cat;
    elsif u.status = 'diajukan' then
      raise exception 'Usulan sedang di meja %. Pengembalian pada tahap ini lewat disposisi.', public.fn_nama_tahap(v_tahap);
    else
      raise exception 'Hanya usulan yang sedang diperiksa atau sudah disetujui (belum diinput SAKTI) yang dapat dikembalikan.';
    end if;
    v_baru := 'dikembalikan';
  else
    raise exception 'Aksi tidak dikenal.';
  end if;
  update public.usulan_revisi
     set status = v_baru, tahap = null, tahap_sejak = case when v_baru = 'disetujui' then now() end, diubah_pada = now(),
         hasil_periksa = coalesce(h, hasil_periksa),
         izin_dibatasi = case when v_baru = 'dikembalikan' then null else izin_dibatasi end,
         aturan = case when v_baru = 'dikembalikan' then null else aturan end
   where id = p_id;
  perform public.fn_log_usulan(p_id, v_baru, v_cat);
  return jsonb_build_object('id', p_id, 'status', v_baru);
end $function$;

CREATE OR REPLACE FUNCTION public.jenis_usulan(p_id bigint)
 RETURNS text[]
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u record; v text[] := '{}';
begin
  select * into u from public.usulan_revisi x where x.id = p_id
     and (public.fn_pengelola() or public.fn_semua() or x.dibuat_oleh = auth.uid() or (x.kategori is not null and public.fn_boleh(x.kategori, x.unit)));
  if not found then raise exception 'Usulan tidak ditemukan.'; end if;
  if not exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id) then return v; end if;

  -- tingkat pergeseran: tingkat terkecil yang neto perubahannya nol di setiap kelompok
  if not exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id group by prog, kro, ro, komp, sub, akun having sum(m_jumlah - s_jumlah) <> 0) then
    v := v || 'Perubahan rincian dalam akun yang sama (pagu akun tetap)'::text;
  elsif not exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id group by prog, kro, ro, komp, sub having sum(m_jumlah - s_jumlah) <> 0) then
    v := v || 'Pergeseran anggaran antar akun dalam satu sub komponen'::text;
  elsif not exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id group by prog, kro, ro, komp having sum(m_jumlah - s_jumlah) <> 0) then
    v := v || 'Pergeseran anggaran antar sub komponen dalam satu komponen'::text;
  elsif not exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id group by prog, kro, ro having sum(m_jumlah - s_jumlah) <> 0) then
    v := v || 'Pergeseran anggaran antar komponen dalam satu RO'::text;
  elsif not exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id group by prog, kro having sum(m_jumlah - s_jumlah) <> 0) then
    v := v || 'Pergeseran anggaran antar RO dalam satu KRO'::text;
  elsif not exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id group by prog having sum(m_jumlah - s_jumlah) <> 0) then
    v := v || 'Pergeseran anggaran antar KRO dalam satu program'::text;
  else
    v := v || 'Pergeseran anggaran antar program'::text;
  end if;

  if exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id group by left(akun, 2) having sum(m_jumlah - s_jumlah) <> 0) then
    v := v || 'Pergeseran antar jenis belanja'::text;
  end if;
  if exists (select 1 from public.usulan_revisi_baris b where b.usulan_id = p_id and b.aksi = 'tambah' and not exists (
               select 1 from public.anggaran a where a.versi_id = u.versi_id and a.prog = b.prog and a.kro = b.kro and a.ro = b.ro and a.sub = b.sub)) then
    v := v || 'Penambahan sub komponen baru'::text;
  end if;
  if exists (select 1 from public.usulan_revisi_baris b where b.usulan_id = p_id and b.aksi = 'tambah' and not exists (
               select 1 from public.anggaran a where a.versi_id = u.versi_id and a.prog = b.prog and a.kro = b.kro and a.ro = b.ro and a.sub = b.sub and a.akun = b.akun)) then
    v := v || 'Penambahan akun baru'::text;
  end if;
  if exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id and aksi = 'tambah') then v := v || 'Penambahan detail'::text; end if;
  if exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id and aksi = 'hapus') then v := v || 'Penghapusan detail'::text; end if;
  if exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id and aksi = 'ubah'
               and (m_volume is distinct from s_volume or m_harga is distinct from s_harga or m_satuan <> s_satuan)) then
    v := v || 'Perubahan volume / harga satuan'::text;
  end if;
  if exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id and aksi in ('ubah', 'tambah')
               and coalesce(m_blokir, false) and not coalesce(blokir, false)) then
    v := v || 'Pemblokiran anggaran'::text;
  end if;
  if exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id and aksi = 'ubah'
               and coalesce(blokir, false) and not coalesce(m_blokir, false)) then
    v := v || 'Pembukaan blokir'::text;
  end if;
  return v;
end;
$function$;

CREATE OR REPLACE FUNCTION public.kunci_dipa_usulan(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u record; m record; v_tunggu text; v_beda text; v_n int := 0; h jsonb; v_lewat text;
begin
  if not public.fn_pengelola() then raise exception 'DIPA Usulan hanya dapat dikunci Admin Utama.'; end if;
  select * into u from public.usulan_revisi where id = p_id for update;
  if not found or not u.gabungan then raise exception 'DIPA Usulan tidak ditemukan.'; end if;
  if u.status not in ('draf', 'dikembalikan') then raise exception 'DIPA Usulan sudah dikunci.'; end if;
  select string_agg(coalesce(nullif(x.unit, ''), x.kategori) || ' (' || public.fn_nama_tahap(coalesce(x.tahap, 'PERIKSA')) || ')', ', ') into v_tunggu
    from public.usulan_revisi x where x.histori and not x.gabungan and x.versi_id = u.versi_id and x.kategori = 'Fakultas' and x.status = 'diajukan';
  if v_tunggu is not null then
    raise exception 'Masih ada usulan fakultas yang sedang diproses: %. Setujui atau kembalikan lebih dulu sebelum mengunci DIPA Usulan.', v_tunggu;
  end if;
  perform set_config('lantera.gabungan', '1', true);
  perform public.fn_pulihkan_fakultas(p_id);
  for m in select * from public.usulan_revisi x where x.histori and not x.gabungan and x.versi_id = u.versi_id and x.kategori = 'Fakultas'
                                               and x.status = 'disetujui' order by x.id loop
    delete from public.usulan_salinan where usulan_id = p_id and kategori = m.kategori and unit is not distinct from m.unit;
    insert into public.usulan_salinan (usulan_id, anggaran_id, urutan, prog, prog_n, keg, keg_n, kro, kro_n, ro, ro_n, komp, komp_n,
                                       sub, sub_n, akun, akun_n, sumber, kategori, unit, judul, judul2, uraian, volume, satuan, harga, jumlah, blokir)
    select p_id, s.anggaran_id, s.urutan, s.prog, s.prog_n, s.keg, s.keg_n, s.kro, s.kro_n, s.ro, s.ro_n, s.komp, s.komp_n,
           s.sub, s.sub_n, s.akun, s.akun_n, s.sumber, s.kategori, s.unit, s.judul, s.judul2, s.uraian, s.volume, s.satuan, s.harga, s.jumlah, s.blokir
      from public.usulan_salinan s where s.usulan_id = m.id;
    update public.usulan_revisi set gabungan_id = p_id where id = m.id;
    perform public.fn_log_usulan(m.id, 'digabung', 'Masuk ' || u.judul || ' (#' || p_id || ')');
    v_n := v_n + 1;
  end loop;
  perform public.fn_susun_baris(p_id);

  -- pagu harus seimbang per sumber dana
  select string_agg(public.fn_rp(abs(d)::bigint) || ' ' || case when d > 0 then 'lebih' else 'kurang' end || ' pada ' || case s when 'PNP' then 'PNBP' else s end, '; ') into v_beda
    from (select coalesce(a.sumber, b.sumber) s, coalesce(a.j, 0) - coalesce(b.j, 0) d
            from (select sumber, sum(jumlah) j from public.usulan_salinan where usulan_id = p_id group by 1) a
            full join (select sumber, sum(jumlah) j from public.anggaran where versi_id = u.versi_id group by 1) b on b.sumber = a.sumber) z
   where d <> 0;
  if v_beda is not null then raise exception 'DIPA Usulan belum seimbang: selisih Rp %. Seimbangkan pagu non-fakultas lebih dulu.', v_beda; end if;
  h := public.periksa_usulan(p_id);
  if jsonb_array_length(h->'tolak') > 0 then
    raise exception 'DIPA Usulan belum memenuhi aturan: %', (select string_agg(x, ' ') from jsonb_array_elements_text(h->'tolak') x);
  end if;
  select string_agg(coalesce(nullif(x.unit, ''), x.kategori) || ' (' || x.status || ')', ', ') into v_lewat
    from public.usulan_revisi x where x.histori and not x.gabungan and x.versi_id = u.versi_id and x.kategori = 'Fakultas' and x.status in ('draf', 'dikembalikan');
  update public.usulan_revisi
     set status = 'disetujui', hasil_periksa = h, jenis_revisi = public.jenis_usulan(p_id), perlu_telaah = jsonb_array_length(h->'telaah') > 0,
         diajukan_pada = now(), tahap = null, tahap_sejak = now(), diubah_pada = now()
   where id = p_id;
  perform public.fn_log_usulan(p_id, 'disetujui', 'Selesai & Kunci · ' || v_n || ' usulan fakultas digabung' ||
    case when v_lewat is not null then ' · tidak ikut (tetap DIPA asli): ' || v_lewat else '' end);
  return jsonb_build_object('id', p_id, 'status', 'disetujui', 'digabung', v_n, 'tidak_ikut', v_lewat);
end $function$;

CREATE OR REPLACE FUNCTION public.fn_jaga_ta()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare j jsonb; th int[]; t int;
begin
  -- proses sistem/migrasi (tanpa pengguna) dan perubahan berantai dari pemicu lain (mis. FK on delete set null)
  if auth.uid() is null or pg_trigger_depth() > 1 then return coalesce(new, old); end if;
  if tg_argv[1] = 'data' and public.fn_pengelola() then return coalesce(new, old); end if;
  foreach j in array array[case when tg_op <> 'INSERT' then to_jsonb(old) end, case when tg_op <> 'DELETE' then to_jsonb(new) end] loop
    continue when j is null;
    t := case tg_argv[0]
           when 'tahun'   then (j->>'tahun')::int
           when 'usulan'  then (select u.tahun from public.usulan_revisi u where u.id = (j->>'usulan_id')::bigint)
           when 'periode' then extract(year from (j->>'periode')::date)::int
         end;
    if t is not null then th := th || t; end if;
  end loop;
  foreach t in array coalesce(th, '{}') loop
    if public.fn_ta_tutup(t) then
      raise exception 'Tahun Anggaran % sudah ditutup (tutup buku 31 Desember %). %', t, t,
        case when tg_argv[1] = 'data' then 'Hanya Admin Utama yang dapat mengunggah atau menghapus data TA yang sudah ditutup.'
             else 'Data hanya dapat dilihat; revisi tidak dapat dibuat atau diubah lagi.' end;
    end if;
  end loop;
  return coalesce(new, old);
end $function$;

CREATE OR REPLACE FUNCTION public.lepas_alih_fakultas(p_id bigint, p_unit text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare g record; a record; v_unit text := btrim(coalesce(p_unit, ''));
begin
  if not public.fn_pengelola() then raise exception 'Hanya Admin Utama.'; end if;
  select * into g from public.usulan_revisi where id = p_id for update;
  if not found or not g.gabungan then raise exception 'DIPA Usulan tidak ditemukan.'; end if;
  if g.status not in ('draf', 'dikembalikan') then raise exception 'DIPA Usulan sudah dikunci. Buka kunci lebih dulu.'; end if;
  delete from public.gabungan_alih where usulan_id = p_id and kategori = 'Fakultas' and unit = v_unit returning * into a;
  if not found then raise exception 'Anggaran % tidak sedang diambil alih.', v_unit; end if;
  if a.berita_id is not null then delete from public.pengumuman where id = a.berita_id; end if;
  perform public.fn_pulihkan_fakultas(p_id);           -- anggaran fakultas itu kembali ke DIPA asli
  perform public.fn_susun_baris(p_id);
  perform public.fn_log_usulan(p_id, 'lepas_alih', 'Ambil alih anggaran ' || v_unit || ' dilepas; anggarannya kembali ke DIPA asli');
  return jsonb_build_object('id', p_id, 'unit', v_unit);
end $function$;

CREATE OR REPLACE FUNCTION public.validasi_usulan(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u record; h jsonb;
begin
  select * into u from public.usulan_revisi x where x.id = p_id
     and (x.dibuat_oleh = auth.uid() or public.fn_pengelola() or public.fn_semua() or (x.kategori is not null and public.fn_boleh(x.kategori, x.unit)));
  if not found then raise exception 'Usulan tidak ditemukan.'; end if;
  h := public.periksa_usulan(p_id);
  if u.status in ('draf', 'dikembalikan') then
    update public.usulan_revisi set hasil_periksa = h where id = p_id;
  end if;
  return h;
end $function$;

CREATE OR REPLACE FUNCTION public.disposisi_usulan(p_id bigint, p_aksi text, p_catatan text, p_izin boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u record; v_jab text; v_cat text := left(coalesce(btrim(p_catatan), ''), 2000); v_ke text; h jsonb; v_atas boolean; v_email text;
begin
  select * into u from public.usulan_revisi where id = p_id for update;
  if not found then raise exception 'Usulan tidak ditemukan.'; end if;
  if u.status <> 'diajukan' or coalesce(u.tahap, '') not in ('REKTOR', 'WAREK2', 'KARO', 'KATIM') then
    raise exception 'Usulan ini tidak sedang dalam tahap disposisi.';
  end if;
  select jabatan, email into v_jab, v_email from public.pengguna where id = auth.uid() and aktif;
  v_atas := coalesce(v_jab, '') <> u.tahap;
  if v_atas and not public.fn_pengelola() then
    raise exception 'Usulan ini sedang di meja %. Disposisi hanya dapat dilakukan %.', public.fn_nama_tahap(u.tahap), public.fn_nama_tahap(u.tahap);
  end if;

  if p_aksi = 'kembalikan' then
    if length(v_cat) < 3 then raise exception 'Catatan wajib diisi saat mengembalikan usulan ke fakultas.'; end if;
    update public.usulan_revisi set status = 'dikembalikan', tahap = null, tahap_sejak = null, izin_dibatasi = null, aturan = null, diubah_pada = now() where id = p_id;
    insert into public.usulan_disposisi (usulan_id, tahap, aksi, ke, catatan, email, atas_nama) values (p_id, u.tahap, 'kembalikan', 'Fakultas/unit', v_cat, coalesce(v_email, ''), v_atas);
    perform public.fn_log_usulan(p_id, 'dikembalikan', 'Dikembalikan ' || public.fn_nama_tahap(u.tahap) || case when v_atas then ' (atas nama, oleh Admin Utama)' else '' end || ' — ' || v_cat);
    return jsonb_build_object('id', p_id, 'status', 'dikembalikan');
  elsif p_aksi <> 'teruskan' then
    raise exception 'Aksi disposisi tidak dikenal.';
  end if;

  if u.tahap = 'KATIM' then
    h := public.periksa_usulan(p_id);
    if jsonb_array_length(h->'tolak') > 0 then
      raise exception 'Usulan tidak lagi memenuhi aturan: %', (select string_agg(x, ' ') from jsonb_array_elements_text(h->'tolak') x);
    end if;
    if jsonb_array_length(h->'dibatasi') > 0 then
      if not coalesce(p_izin, false) then
        raise exception 'Usulan memuat pergeseran yang dibatasi. Centang "Izinkan" dengan dasar izin pada catatan, atau kembalikan ke fakultas.';
      end if;
      if length(v_cat) < 5 then raise exception 'Tuliskan dasar izin pergeseran yang dibatasi pada catatan.'; end if;
      update public.usulan_revisi set izin_dibatasi = jsonb_build_object('email', coalesce(v_email, ''), 'waktu', now(), 'dasar', v_cat, 'atas_nama', v_atas)
       where id = p_id;
    end if;
  end if;

  v_ke := public.fn_tahap_berikut(u.tahap);
  update public.usulan_revisi set tahap = v_ke, tahap_sejak = now(), diubah_pada = now() where id = p_id;
  insert into public.usulan_disposisi (usulan_id, tahap, aksi, ke, catatan, izin, email, atas_nama)
  values (p_id, u.tahap, 'teruskan', public.fn_nama_tahap(v_ke), v_cat, coalesce(p_izin, false) and u.tahap = 'KATIM', coalesce(v_email, ''), v_atas);
  perform public.fn_log_usulan(p_id, 'disposisi', public.fn_nama_tahap(u.tahap) || ' → ' || public.fn_nama_tahap(v_ke) ||
    case when v_atas then ' (atas nama, oleh Admin Utama)' else '' end ||
    case when coalesce(p_izin, false) and u.tahap = 'KATIM' then ' · pergeseran dibatasi diizinkan' else '' end ||
    case when v_cat <> '' then ' — ' || v_cat else '' end);
  return jsonb_build_object('id', p_id, 'status', 'diajukan', 'tahap', v_ke);
end $function$;

CREATE OR REPLACE FUNCTION public.buka_kunci_dipa_usulan(p_id bigint, p_catatan text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u record; m record; v_cat text := coalesce(btrim(p_catatan), '');
begin
  if not public.fn_pengelola() then raise exception 'Kunci DIPA Usulan hanya dapat dibuka Admin Utama.'; end if;
  select * into u from public.usulan_revisi where id = p_id for update;
  if not found or not u.gabungan then raise exception 'DIPA Usulan tidak ditemukan.'; end if;
  if u.status <> 'disetujui' then raise exception 'Hanya DIPA Usulan yang sudah dikunci (belum diinput SAKTI) yang dapat dibuka kuncinya.'; end if;
  if length(v_cat) < 3 then raise exception 'Alasan membuka kunci wajib diisi.'; end if;
  perform set_config('lantera.gabungan', '1', true);
  for m in select id from public.usulan_revisi where gabungan_id = p_id loop
    update public.usulan_revisi set gabungan_id = null where id = m.id;
    perform public.fn_log_usulan(m.id, 'disetujui', 'Kunci DIPA Usulan dibuka — ' || v_cat);
  end loop;
  perform public.fn_pulihkan_fakultas(p_id);
  perform public.fn_susun_baris(p_id);
  update public.usulan_revisi set status = 'draf', diubah_pada = now() where id = p_id;
  perform public.fn_log_usulan(p_id, 'dikembalikan', 'Kunci dibuka — ' || v_cat);
  return jsonb_build_object('id', p_id, 'status', 'draf');
end $function$;

CREATE OR REPLACE FUNCTION public.terapkan_aturan_rkk(p_tahun integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_n int; v_lain int;
begin
  if not (public.fn_pengelola() or public.fn_hak('unggah')) then raise exception 'Anda tidak memiliki hak mengelola data.'; end if;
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

CREATE OR REPLACE FUNCTION public.ambil_alih_fakultas(p_id bigint, p_unit text, p_alasan text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare g record; x record; v_cat text := btrim(coalesce(p_alasan, '')); v_unit text := btrim(coalesce(p_unit, '')); v_email text; v_berita bigint;
begin
  if not public.fn_pengelola() then raise exception 'Anggaran fakultas hanya dapat diambil alih Admin Utama.'; end if;
  select * into g from public.usulan_revisi where id = p_id for update;
  if not found or not g.gabungan then raise exception 'DIPA Usulan tidak ditemukan.'; end if;
  if g.status not in ('draf', 'dikembalikan') then raise exception 'DIPA Usulan sudah dikunci. Buka kunci lebih dulu.'; end if;
  if length(v_cat) < 5 then raise exception 'Alasan mengambil alih wajib diisi (minimal 5 karakter).'; end if;
  if not exists (select 1 from public.anggaran where versi_id = g.versi_id and kategori = 'Fakultas' and coalesce(unit, '') = v_unit) then
    raise exception 'Fakultas % tidak ada pada DIPA ini.', v_unit;
  end if;
  if exists (select 1 from public.gabungan_alih where usulan_id = p_id and kategori = 'Fakultas' and unit = v_unit) then
    raise exception 'Anggaran % sudah diambil alih.', v_unit;
  end if;
  select id, judul, status into x from public.usulan_revisi
   where versi_id = g.versi_id and histori and not gabungan and kategori = 'Fakultas' and coalesce(unit, '') = v_unit
     and status in ('draf', 'diajukan', 'dikembalikan', 'disetujui') order by id desc limit 1;
  if found then
    raise exception '% masih memiliki % (#%, status %) pada putaran ini. Usulan itu harus dibatalkan lebih dulu sebelum anggarannya diambil alih.', v_unit, x.judul, x.id, x.status;
  end if;
  select email into v_email from public.pengguna where id = auth.uid();
  -- pemberitahuan untuk fakultas (berita internal bersasaran)
  insert into public.pengumuman (judul, isi, jenis, publik, terbit, mulai, sampai, bentuk)
  values ('Anggaran ' || v_unit || ' direvisi langsung oleh Admin Utama',
          'Pada ' || g.judul || ', anggaran ' || v_unit || ' diambil alih Admin Utama untuk direvisi langsung. Alasan: ' || v_cat ||
          '. Selama diambil alih, ' || v_unit || ' tidak dapat membentuk usulan revisi pada periode ini.',
          'info', false, true, now(), now() + interval '30 days', 'redaksi')
  returning id into v_berita;
  insert into public.pengumuman_sasaran (pengumuman_id, kategori, unit) values (v_berita, 'Fakultas', v_unit);
  insert into public.gabungan_alih (usulan_id, kategori, unit, alasan, email, berita_id) values (p_id, 'Fakultas', v_unit, v_cat, coalesce(v_email, ''), v_berita);
  perform public.fn_log_usulan(p_id, 'ambil_alih', 'Anggaran ' || v_unit || ' diambil alih — ' || v_cat);
  return jsonb_build_object('id', p_id, 'unit', v_unit);
end $function$;

CREATE OR REPLACE FUNCTION public.fn_modul_boleh(p_modul text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select auth.uid() is null or public.fn_pengelola() or coalesce((
    select public.fn_peran() = any (m.peran) and not public.fn_peran() = any (m.kunci)
      from public.modul_akses m where m.modul = p_modul and m.tahun = public.fn_tahun_modul(public.fn_ta_sesi())), true);
$function$;

CREATE OR REPLACE FUNCTION public.fn_usulan_berkas(p_name text, p_tulis boolean)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_f text := split_part(coalesce(p_name, ''), '/', 1); u record;
begin
  if v_f = 'templat' then
    return case when p_tulis then public.fn_superadmin() else public.fn_peran() <> '' end;
  end if;
  if v_f !~ '^[0-9]{1,18}$' then return false; end if;
  select id, status, dibuat_oleh, kategori, unit into u from public.usulan_revisi where id = v_f::bigint;
  if not found then return false; end if;
  if p_tulis then
    return public.fn_pengelola() or (u.dibuat_oleh = auth.uid() and u.status in ('draf', 'dikembalikan'));
  end if;
  return public.fn_pengelola() or public.fn_semua() or u.dibuat_oleh = auth.uid()
      or (u.kategori is not null and public.fn_boleh(u.kategori, u.unit));
end $function$;

CREATE OR REPLACE FUNCTION public.fn_hak_pengguna(p_uid uuid, p_hak text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.pengguna g where g.id = p_uid and g.aktif
                   and (g.peran in ('SUPERADMIN', 'UTAMA') or (g.peran in ('PERENCANAAN', 'KATIM', 'ADMIN') and p_hak = any (g.hak))));
$function$;

CREATE OR REPLACE FUNCTION public.fn_wajib_surat(p_peran text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$ select coalesce(p_peran, '') not in ('SUPERADMIN', 'UTAMA', 'PERENCANAAN', 'KATIM', 'ADMIN') $function$;

CREATE OR REPLACE FUNCTION public.fn_semua()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.fn_peran() in ('ADMIN', 'PIMPINAN', 'PERENCANAAN', 'KATIM', 'UTAMA');
$function$;

CREATE OR REPLACE FUNCTION public.fn_nama_tahap(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
  select case p when 'REKTOR' then 'Rektor' when 'WAREK2' then 'Wakil Rektor II' when 'KARO' then 'Kepala Biro'
                when 'KATIM' then 'Ketua Tim Perencanaan' when 'PERIKSA' then 'Pemeriksaan' when 'VERIF' then 'Persetujuan Admin Utama'
                else coalesce(p, '') end
$function$;

CREATE OR REPLACE FUNCTION public.fn_bentuk_dipa_usulan(p_tahun integer, p_periode bigint)
 RETURNS bigint
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v record; g record; v_id bigint; v_sa uuid; v_pagu bigint; v_no int;
begin
  select * into v from public.anggaran_versi where tahun = p_tahun order by posisi desc limit 1;
  if not found then raise exception 'Belum ada RKK TA %. Unggah RKK DIPA terakhir di Kelola Data sebelum membuka periode revisi.', p_tahun; end if;
  select * into g from public.usulan_revisi where tahun = p_tahun and gabungan and status <> 'selesai' order by id desc limit 1;
  if found then
    if g.versi_id = v.id and g.status = 'diinput_sakti' then
      raise exception '% sudah diinput ke SAKTI. Unggah RKK DIPA – Revisi ke % di Kelola Data sebelum membuka periode revisi baru.', g.judul, coalesce(v.revisi_ke, 0) + 1;
    end if;
    if g.versi_id = v.id then return g.id; end if;            -- periode tambahan: memakai DIPA Usulan yang sama
    if g.status in ('draf', 'dikembalikan', 'disetujui') then
      raise exception '% (#%) dibentuk dari DIPA lama dan belum selesai. Selesaikan atau hapus lebih dulu.', g.judul, g.id;
    end if;
  end if;
  select id into v_sa from public.pengguna where peran in ('UTAMA', 'SUPERADMIN') and aktif order by (peran = 'UTAMA') desc, dibuat_pada limit 1;   -- pemilik DIPA Usulan: Admin Utama
  select coalesce(sum(jumlah), 0) into v_pagu from public.anggaran where versi_id = v.id;
  v_no := coalesce(v.revisi_ke, 0) + 1;
  insert into public.usulan_revisi (tahun, versi_id, kategori, unit, lintas_unit, judul, alasan, histori, gabungan, periode_id, revisi_ke,
                                    pagu_awal, pagu_usulan, dibuat_oleh, dibuat_email)
  values (p_tahun, v.id, null, null, true, 'DIPA Usulan Revisi ke ' || v_no, 'Buku besar revisi seluruh satker periode ini.', true, true, p_periode, v_no,
          v_pagu, v_pagu, coalesce(v_sa, auth.uid()), coalesce((select email from public.pengguna where id = coalesce(v_sa, auth.uid())), ''))
  returning id into v_id;
  insert into public.usulan_salinan (usulan_id, anggaran_id, urutan, prog, prog_n, keg, keg_n, kro, kro_n, ro, ro_n, komp, komp_n,
                                     sub, sub_n, akun, akun_n, sumber, kategori, unit, judul, judul2, uraian, volume, satuan, harga, jumlah, blokir)
  select v_id, x.id, x.urutan, x.prog, x.prog_n, x.keg, x.keg_n, x.kro, x.kro_n, x.ro, x.ro_n, x.komp, x.komp_n,
         x.sub, x.sub_n, x.akun, x.akun_n, x.sumber, x.kategori, x.unit, x.judul, x.judul2, x.uraian, x.volume, x.satuan, x.harga, x.jumlah, x.blokir
    from public.anggaran x where x.versi_id = v.id;
  perform public.fn_log_usulan(v_id, 'dibuat', 'DIPA Usulan dibentuk saat periode revisi dibuka · Histori awal: DIPA – Revisi ke ' || coalesce(v.revisi_ke::text, '?') ||
                                              ' (posisi ' || to_char(v.posisi, 'DD-MM-YYYY') || ')');
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.simpan_pengguna(p_id uuid, p_peran text, p_aktif boolean, p_keterangan text, p_cakupan jsonb DEFAULT '[]'::jsonb, p_hak text[] DEFAULT '{}'::text[], p_jabatan text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_hak text[]; v_jab text := coalesce(btrim(p_jabatan), '');
begin
  if not public.fn_superadmin() then raise exception 'Hanya Super admin yang boleh mengubah pengguna.'; end if;
  if p_peran not in ('UTAMA', 'PERENCANAAN', 'KATIM', 'ADMIN', 'PIMPINAN', 'UNIT') then raise exception 'Peran tidak dikenal.'; end if;
  if p_peran = 'KATIM' then v_jab := 'KATIM'; end if;   -- Ketua Tim selalu memegang tahap disposisi Ketua Tim
  if p_id = auth.uid() then raise exception 'Tidak bisa menurunkan atau menonaktifkan akun sendiri.'; end if;
  if v_jab not in ('', 'REKTOR', 'WAREK2', 'KARO', 'KATIM') then raise exception 'Jabatan tidak dikenal.'; end if;
  if v_jab <> '' and p_peran not in ('PIMPINAN', 'PERENCANAAN', 'KATIM') then raise exception 'Jabatan disposisi hanya untuk peran Pimpinan, Ketua Tim, atau Admin perencanaan.'; end if;
  v_hak := case when p_peran in ('PERENCANAAN', 'KATIM', 'ADMIN') then
             coalesce((select array_agg(distinct h order by h) from unnest(coalesce(p_hak, '{}')) h
                        where h = any (array['usulan', 'satker', 'periksa', 'setujui', 'sakti', 'periode', 'blokir', 'unggah', 'berita'])), '{}')
           else '{}' end;
  if 'satker' = any (v_hak) and not 'usulan' = any (v_hak) then v_hak := array_append(v_hak, 'usulan'); end if;

  update public.pengguna
     set peran = p_peran, aktif = coalesce(p_aktif, false), keterangan = coalesce(p_keterangan, ''), hak = v_hak, jabatan = v_jab
   where id = p_id;
  if not found then raise exception 'Pengguna tidak ditemukan.'; end if;

  delete from public.pengguna_cakupan where user_id = p_id;
  -- UNIT: cakupan data; Admin perencanaan/keuangan dengan hak usulan/periksa: cakupan unit (kosong = semua unit)
  if p_peran = 'UNIT' or (p_peran in ('PERENCANAAN', 'KATIM', 'ADMIN') and ('usulan' = any (v_hak) or 'periksa' = any (v_hak)) and not 'satker' = any (v_hak)) then
    insert into public.pengguna_cakupan (user_id, kategori, unit)
    select p_id, c.kategori, coalesce(c.unit, '')
      from jsonb_to_recordset(coalesce(p_cakupan, '[]'::jsonb)) as c(kategori text, unit text)
     where c.kategori in ('Fakultas', 'Rektorat')
    on conflict do nothing;
  end if;
  return jsonb_build_object('id', p_id, 'status', 'disimpan', 'hak', to_jsonb(v_hak), 'jabatan', v_jab);
end $function$;

-- DIPA Usulan yang masih berjalan dan dibuat atas nama Super admin dipindah ke Admin Utama begitu akunnya dibuat
-- (lihat fungsi pindah_pengelola_dipa_usulan di bawah; dijalankan otomatis saat akun Admin Utama pertama disimpan).
create or replace function public.fn_pindah_pemilik_dipa()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.peran = 'UTAMA' and new.aktif and (tg_op = 'INSERT' or old.peran is distinct from 'UTAMA' or not old.aktif) then
    perform set_config('lantera.gabungan', '1', true);
    update public.usulan_revisi u set dibuat_oleh = new.id, dibuat_email = new.email, pembuat_peran = 'UTAMA'
     where u.gabungan and u.status in ('draf', 'dikembalikan', 'disetujui', 'diinput_sakti')
       and exists (select 1 from public.pengguna g where g.id = u.dibuat_oleh and g.peran = 'SUPERADMIN');
    perform set_config('lantera.gabungan', '', true);
  end if;
  return new;
end $$;
drop trigger if exists pengguna_pindah_pemilik_dipa on public.pengguna;
create trigger pengguna_pindah_pemilik_dipa after insert or update of peran, aktif on public.pengguna
  for each row execute function public.fn_pindah_pemilik_dipa();

-- peran pembuat tetap dikunci, kecuali pemilik usulan berganti (mis. DIPA Usulan dipindah ke Admin Utama)
create or replace function public.fn_jaga_pembuat_peran()
returns trigger language plpgsql set search_path to 'public' as $$
begin
  if new.dibuat_oleh is distinct from old.dibuat_oleh then
    new.pembuat_peran := coalesce((select peran from public.pengguna where id = new.dibuat_oleh), old.pembuat_peran);
  else
    new.pembuat_peran := old.pembuat_peran;
  end if;
  return new;
end $$;

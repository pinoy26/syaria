-- Peran baru KATIM (Ketua Tim Perencanaan): peran tersendiri agar hak & akses modulnya diatur terpisah dari
-- Admin perencanaan (Kelola Fitur & Akses punya kolom sendiri; centang hak di Kelola Pengguna sendiri).
-- Bawaan: setara Admin perencanaan (baca seluruh satker, hak sesuai centang) + otomatis jabatan disposisi KATIM.
-- Persetujuan akhir tetap satu pintu di Super admin.
alter table public.pengguna drop constraint if exists pengguna_peran_check;
alter table public.pengguna add constraint pengguna_peran_check check (peran in ('SUPERADMIN', 'PERENCANAAN', 'KATIM', 'ADMIN', 'PIMPINAN', 'UNIT'));

CREATE OR REPLACE FUNCTION public.fn_semua()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.fn_peran() in ('ADMIN', 'PIMPINAN', 'PERENCANAAN', 'KATIM');
$function$;

CREATE OR REPLACE FUNCTION public.fn_hak_pengguna(p_uid uuid, p_hak text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.pengguna g where g.id = p_uid and g.aktif
                   and (g.peran = 'SUPERADMIN' or (g.peran in ('PERENCANAAN', 'KATIM', 'ADMIN') and p_hak = any (g.hak))));
$function$;

CREATE OR REPLACE FUNCTION public.fn_wajib_surat(p_peran text)
 RETURNS boolean
 LANGUAGE sql
 IMMUTABLE
AS $function$ select coalesce(p_peran, '') not in ('SUPERADMIN', 'PERENCANAAN', 'KATIM', 'ADMIN') $function$;

CREATE OR REPLACE FUNCTION public.periksa_usulan(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  u record; r record; v_peran text; v_delta bigint; v_periode date; v_n int; v_unit boolean;
  v_tolak text[] := '{}'; v_telaah text[] := '{}'; v_batas text[] := '{}';
  n53 bigint; t53 bigint; n52 bigint; t52 bigint; n524 bigint; t524 bigint; a52p int; a52n int; a53p int; a53n int;
  v_at jsonb; f record; v_t text;
begin
  select * into u from public.usulan_revisi where id = p_id;
  if not found then raise exception 'Usulan tidak ditemukan.'; end if;
  select peran into v_peran from public.pengguna where id = u.dibuat_oleh;
  v_unit := coalesce(u.pembuat_peran, v_peran) = 'UNIT';
  -- aturan: salinan saat usulan dikirim, atau aturan yang berlaku sekarang
  v_at := coalesce(u.aturan, (select jsonb_object_agg(kode, tingkat) from public.aturan_revisi));

  if not exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id) then
    v_tolak := v_tolak || 'Usulan belum berisi perubahan.'::text;
  end if;

  select coalesce(sum(m_jumlah - s_jumlah), 0) into v_delta from public.usulan_revisi_baris where usulan_id = p_id;
  if v_delta <> 0 then
    v_tolak := v_tolak || format('Usulan tidak seimbang: selisih Rp %s. Pagu yang dikurangi harus sama dengan yang ditambahkan.', public.fn_rp(v_delta));
  end if;

  if exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id group by sumber having sum(m_jumlah - s_jumlah) <> 0) then
    v_tolak := v_tolak || 'Pergeseran antar sumber dana (RM ↔ PNBP) tidak diperbolehkan.'::text;
  end if;

  if v_peran = 'UNIT' and exists (select 1 from public.usulan_revisi_baris where usulan_id = p_id and left(akun, 2) = '51') then
    v_tolak := v_tolak || 'Akun 51 (Belanja Pegawai) dikunci untuk fakultas/unit.'::text;
  end if;

  for r in
    select b.uraian, b.aksi, b.m_jumlah, k.blokir bl, k.realisasi sd, a.jumlah j
      from public.usulan_revisi_baris b
      join public.blokir_item(u.versi_id) k on k.anggaran_id = b.anggaran_id
      join public.anggaran a on a.id = b.anggaran_id
     where b.usulan_id = p_id and k.blokir > 0
       and (b.aksi = 'hapus' or (k.blokir >= a.jumlah and b.m_jumlah <> a.jumlah) or b.m_jumlah < k.blokir + k.realisasi)
  loop
    v_tolak := v_tolak || case when r.aksi = 'hapus' then format('Item "%s" memiliki blokir Rp %s dan tidak dapat dihapus.', r.uraian, public.fn_rp(r.bl))
                               when r.bl >= r.j then format('Item "%s" diblokir penuh (Rp %s) dan tidak dapat diubah.', r.uraian, public.fn_rp(r.bl))
                               else format('Jumlah "%s" minimal Rp %s (blokir Rp %s + realisasi Rp %s).', r.uraian, public.fn_rp(r.bl + r.sd), public.fn_rp(r.bl), public.fn_rp(r.sd)) end;
  end loop;

  for r in
    select b.uraian, b.aksi, b.m_jumlah, k.realisasi sd
      from public.usulan_revisi_baris b
      join public.blokir_item(u.versi_id) k on k.anggaran_id = b.anggaran_id
     where b.usulan_id = p_id and k.blokir = 0 and k.realisasi > 0 and (b.aksi = 'hapus' or (b.m_jumlah < k.realisasi and b.m_jumlah < b.s_jumlah))
  loop
    v_tolak := v_tolak || case when r.aksi = 'hapus' then format('Detail "%s" sudah terealisasi Rp %s dan tidak dapat dihapus atau dipindah.', r.uraian, public.fn_rp(r.sd))
                               else format('Jumlah "%s" menjadi Rp %s, di bawah realisasinya Rp %s.', r.uraian, public.fn_rp(r.m_jumlah), public.fn_rp(r.sd)) end;
  end loop;

  select count(distinct coalesce(kategori, '') || '|' || coalesce(unit, '')) into v_n from public.usulan_revisi_baris where usulan_id = p_id;
  if v_n > 1 and not public.fn_hak_pengguna(u.dibuat_oleh, 'satker') then
    v_tolak := v_tolak || 'Pergeseran antar fakultas/unit hanya dapat dilakukan Admin perencanaan.'::text;
  end if;
  if v_peran = 'UNIT' and exists (
       select 1 from public.usulan_revisi_baris b where b.usulan_id = p_id and not exists (
         select 1 from public.pengguna_cakupan c where c.user_id = u.dibuat_oleh and c.kategori = b.kategori and (c.unit = '' or c.unit = b.unit))) then
    v_tolak := v_tolak || 'Usulan memuat item di luar cakupan unit Anda.'::text;
  end if;
  if v_peran in ('PERENCANAAN', 'KATIM', 'ADMIN') and exists (
       select 1 from public.usulan_revisi_baris b where b.usulan_id = p_id and not public.fn_unit_usulan_pengguna(u.dibuat_oleh, b.kategori, b.unit)) then
    v_tolak := v_tolak || 'Usulan memuat item di luar cakupan usulan pembuatnya.'::text;
  end if;

  select max(periode) into v_periode from public.periode where extract(year from periode)::int = u.tahun;
  if v_periode is not null then
    for r in
      with d as (select prog, kro, ro, sub, akun, sum(m_jumlah - s_jumlah) delta from public.usulan_revisi_baris
                  where usulan_id = p_id group by 1,2,3,4,5 having sum(m_jumlah - s_jumlah) < 0),
           g as (select prog, kro, ro, sub, akun, sum(jumlah) pagu from public.anggaran where versi_id = u.versi_id group by 1,2,3,4,5),
           s as (select prog, kro, ro, sub, akun, sum(sd) sd from public.realisasi where periode = v_periode group by 1,2,3,4,5)
      select d.sub, d.akun, (g.pagu + d.delta)::bigint baru, coalesce(s.sd, 0)::bigint sd
        from d join g using (prog, kro, ro, sub, akun) left join s using (prog, kro, ro, sub, akun)
       where g.pagu + d.delta < coalesce(s.sd, 0)
    loop
      v_tolak := v_tolak || format('Pagu sub komponen %s akun %s menjadi Rp %s, di bawah realisasinya Rp %s.', r.sub, r.akun, public.fn_rp(r.baru), public.fn_rp(r.sd));
    end loop;
  end if;

  -- arah pergeseran antar kelompok jenis belanja (neto per kelompok) dan antar akun dalam kelompok
  select coalesce(sum(d) filter (where k = '53'  and d > 0), 0), coalesce(sum(d) filter (where k = '53'  and d < 0), 0),
         coalesce(sum(d) filter (where k = '52'  and d > 0), 0), coalesce(sum(d) filter (where k = '52'  and d < 0), 0),
         coalesce(sum(d) filter (where k = '524' and d > 0), 0), coalesce(sum(d) filter (where k = '524' and d < 0), 0)
    into n53, t53, n52, t52, n524, t524
    from (select case when akun like '53%' then '53' when akun like '524%' then '524' when akun like '52%' then '52' else 'lain' end k,
                 sum(m_jumlah - s_jumlah) d
            from public.usulan_revisi_baris where usulan_id = p_id group by 1) x;
  select count(*) filter (where akun like '52%' and d > 0), count(*) filter (where akun like '52%' and d < 0),
         count(*) filter (where akun like '53%' and d > 0), count(*) filter (where akun like '53%' and d < 0)
    into a52p, a52n, a53p, a53n
    from (select akun, sum(m_jumlah - s_jumlah) d from public.usulan_revisi_baris where usulan_id = p_id group by akun) y;

  for f in
    select * from (values
      ('g52_53',  n53 > 0 and (t52 < 0 or t524 < 0),  'Pergeseran dari belanja barang (52) ke belanja modal (53).'),
      ('g53_52',  t53 < 0 and (n52 > 0 or n524 > 0),  'Pergeseran dari belanja modal (53) ke belanja barang (52).'),
      ('g52_524', n524 > 0 and t52 < 0,               'Pergeseran dari akun 52 lainnya ke perjalanan dinas (524).'),
      ('g52_52',  a52p > 0 and a52n > 0,              'Pergeseran antar akun belanja barang (52 ke 52).'),
      ('g53_53',  a53p > 0 and a53n > 0,              'Pergeseran antar akun belanja modal (53 ke 53).')
    ) as z(kode, kena, pesan) where kena
  loop
    v_t := coalesce(v_at->>f.kode, 'bebas');
    if v_t = 'bebas' then continue; end if;
    if not v_unit then
      v_telaah := v_telaah || f.pesan;                                  -- usulan Super admin / Admin perencanaan: cukup ditelaah
    elsif v_t = 'dilarang' then
      v_tolak := v_tolak || (f.pesan || ' Pergeseran ini dilarang untuk fakultas/unit.');
    else
      v_batas := v_batas || f.pesan;                                    -- dibatasi: perlu izin Ketua Tim
    end if;
  end loop;

  select count(*) filter (where coalesce(m_blokir, false) and not coalesce(blokir, false)),
         count(*) filter (where aksi = 'ubah' and coalesce(blokir, false) and not coalesce(m_blokir, false))
    into n53, t53 from public.usulan_revisi_baris where usulan_id = p_id and aksi in ('ubah', 'tambah');
  if n53 > 0 then v_telaah := v_telaah || format('Pemblokiran: %s detail diberi tanda blokir (*).', n53); end if;
  if t53 > 0 then v_telaah := v_telaah || format('Pembukaan blokir: %s detail dilepas tanda blokirnya (*).', t53); end if;
  return jsonb_build_object('tolak', to_jsonb(v_tolak), 'telaah', to_jsonb(v_telaah), 'dibatasi', to_jsonb(v_batas),
                            'izin', u.izin_dibatasi is not null, 'selisih', v_delta, 'diperiksa', now());
end $function$;

CREATE OR REPLACE FUNCTION public.simpan_modul_akses(p_rows jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record; v_n int := 0; v_email text;
begin
  if not public.fn_superadmin() then raise exception 'Pengaturan fitur & akses hanya untuk Super admin.'; end if;
  if jsonb_typeof(coalesce(p_rows, 'null'::jsonb)) <> 'array' then raise exception 'Data pengaturan tidak valid.'; end if;
  select email into v_email from public.pengguna where id = auth.uid();
  for r in select * from jsonb_to_recordset(p_rows) as x(modul text, nama text, peran text[], kunci text[], catatan text) loop
    if r.modul is null or r.modul in ('ringkasan', 'kelola-user', 'kelola-fitur') then continue; end if;   -- modul tetap, tidak dapat dikunci
    if exists (select 1 from unnest(coalesce(r.peran, '{}') || coalesce(r.kunci, '{}')) p where p not in ('PERENCANAAN', 'KATIM', 'ADMIN', 'PIMPINAN', 'UNIT')) then
      raise exception 'Peran tidak dikenal pada modul %.', r.modul;
    end if;
    insert into public.modul_akses (modul, nama, peran, kunci, catatan, diubah_pada, diubah_oleh)
    values (r.modul, left(coalesce(r.nama, ''), 120), coalesce(r.peran, '{}'), coalesce(r.kunci, '{}'), left(btrim(coalesce(r.catatan, '')), 500), now(), coalesce(v_email, ''))
    on conflict (modul) do update set nama = excluded.nama, peran = excluded.peran, kunci = excluded.kunci, catatan = excluded.catatan,
                                      diubah_pada = now(), diubah_oleh = excluded.diubah_oleh;
    v_n := v_n + 1;
  end loop;
  return jsonb_build_object('disimpan', v_n);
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
  if p_peran not in ('PERENCANAAN', 'KATIM', 'ADMIN', 'PIMPINAN', 'UNIT') then raise exception 'Peran tidak dikenal.'; end if;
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

-- Kelola Fitur & Akses yang sudah tersimpan: Ketua Tim mengikuti Admin perencanaan sebagai titik awal
update public.modul_akses set
  peran = case when 'PERENCANAAN' = any (peran) and not 'KATIM' = any (peran) then array_append(peran, 'KATIM') else peran end,
  kunci = case when 'PERENCANAAN' = any (kunci) and not 'KATIM' = any (kunci) then array_append(kunci, 'KATIM') else kunci end;

-- akun Ketua Tim yang sudah ada dipindah ke peran baru (hak & cakupannya tetap)
update public.pengguna set peran = 'KATIM', jabatan = 'KATIM' where lower(email) = 'katim@gmail.com' and peran = 'PERENCANAAN';

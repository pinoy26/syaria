-- Alur usulan revisi fakultas (tahap 1):
--   Fakultas: Validasi → surat ttd Dekan → Approve & Kirim
--   Disposisi berjenjang pimpinan (Rektor → Warek II → Kepala Biro → Ketua Tim), jenjang dapat diatur Super admin
--   Ketua Tim memberi izin pergeseran "Dibatasi"; lalu Pemeriksaan Super admin (operator berhak 'periksa' bila diizinkan)
--   Persetujuan satu pintu: Super admin
--   Aturan revisi dapat diatur (Bebas / Dibatasi / Dilarang); periode triwulan otomatis tanggal 1–7

-- ============ jabatan pimpinan ============
alter table public.pengguna add column if not exists jabatan text not null default '';
alter table public.pengguna drop constraint if exists pengguna_jabatan_check;
alter table public.pengguna add constraint pengguna_jabatan_check check (jabatan in ('', 'REKTOR', 'WAREK2', 'KARO', 'KATIM'));

-- ============ kolom alur pada usulan ============
alter table public.usulan_revisi add column if not exists tahap text;
alter table public.usulan_revisi add column if not exists tahap_sejak timestamptz;
alter table public.usulan_revisi add column if not exists izin_dibatasi jsonb;
alter table public.usulan_revisi add column if not exists aturan jsonb;
alter table public.usulan_revisi add column if not exists diverifikasi_oleh text not null default '';
alter table public.usulan_revisi drop constraint if exists usulan_revisi_tahap_check;
alter table public.usulan_revisi add constraint usulan_revisi_tahap_check
  check (tahap is null or tahap in ('REKTOR', 'WAREK2', 'KARO', 'KATIM', 'PERIKSA', 'VERIF'));

-- ============ lembar disposisi ============
create table if not exists public.usulan_disposisi (
  id bigint generated always as identity primary key,
  usulan_id bigint not null references public.usulan_revisi(id) on delete cascade,
  tahap text not null,
  aksi text not null check (aksi in ('teruskan', 'kembalikan')),
  ke text not null default '',
  catatan text not null default '' check (length(catatan) <= 2000),
  izin boolean not null default false,
  oleh uuid default auth.uid(),
  email text not null default '',
  atas_nama boolean not null default false,
  waktu timestamptz not null default now()
);
create index if not exists usulan_disposisi_usulan on public.usulan_disposisi (usulan_id, waktu);
alter table public.usulan_disposisi enable row level security;
drop policy if exists usulan_disposisi_lihat on public.usulan_disposisi;
create policy usulan_disposisi_lihat on public.usulan_disposisi for select to authenticated
  using (exists (select 1 from public.usulan_revisi u where u.id = usulan_disposisi.usulan_id));
grant select on public.usulan_disposisi to authenticated;

-- ============ aturan revisi (Bebas / Dibatasi / Dilarang) ============
create table if not exists public.aturan_revisi (
  kode text primary key,
  nama text not null,
  tingkat text not null check (tingkat in ('bebas', 'dibatasi', 'dilarang')),
  ubah boolean not null default true,       -- false = aturan tetap (tidak dapat diubah)
  urutan int not null default 0,
  diubah_pada timestamptz not null default now()
);
insert into public.aturan_revisi (kode, nama, tingkat, ubah, urutan) values
  ('g52_52',    'Pergeseran antar akun belanja barang (52 ke 52) dalam KRO BGC', 'bebas', true, 1),
  ('g53_53',    'Pergeseran antar akun belanja modal (53 ke 53), termasuk antara KRO CAN dan CAA', 'bebas', true, 2),
  ('g52_53',    'Pergeseran belanja barang (52) ke belanja modal (53)', 'dibatasi', true, 3),
  ('g53_52',    'Pergeseran belanja modal (53) ke belanja barang (52)', 'dibatasi', true, 4),
  ('g52_524',   'Pergeseran akun 52 lainnya ke perjalanan dinas (524)', 'dibatasi', true, 5),
  ('a51',       'Perubahan akun 51 (belanja pegawai) oleh fakultas/unit', 'dilarang', false, 6),
  ('sumber',    'Pergeseran antar sumber dana (RM ↔ PNBP) atau total pagu unit berubah', 'dilarang', false, 7),
  ('realisasi', 'Pagu menjadi lebih kecil dari realisasi', 'dilarang', false, 8),
  ('blokir',    'Membuka atau memasang blokir oleh fakultas/unit', 'dilarang', false, 9),
  ('lintas',    'Pergeseran lintas fakultas/unit oleh fakultas/unit', 'dilarang', false, 10)
on conflict (kode) do nothing;
alter table public.aturan_revisi enable row level security;
drop policy if exists aturan_revisi_lihat on public.aturan_revisi;
create policy aturan_revisi_lihat on public.aturan_revisi for select to authenticated using (public.fn_peran() <> '');
grant select on public.aturan_revisi to authenticated;

create or replace function public.atur_aturan_revisi(p_kode text, p_tingkat text)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if not public.fn_superadmin() then raise exception 'Aturan revisi hanya dapat diubah Super admin.'; end if;
  if p_tingkat not in ('bebas', 'dibatasi', 'dilarang') then raise exception 'Tingkat aturan tidak dikenal.'; end if;
  update public.aturan_revisi set tingkat = p_tingkat, diubah_pada = now() where kode = p_kode and ubah;
  if not found then raise exception 'Aturan tidak ditemukan atau bersifat tetap.'; end if;
  return jsonb_build_object('kode', p_kode, 'tingkat', p_tingkat);
end $$;

-- ============ pengaturan alur & periode ============
insert into public.pengaturan (kunci, nilai, keterangan) values
  ('ALUR_DISPOSISI', 'REKTOR,WAREK2,KARO,KATIM', 'Jenjang disposisi usulan revisi fakultas (urut, dipisah koma)'),
  ('PERIODE_TRIWULAN', '1', 'Periode revisi triwulan otomatis tanggal 1–7 awal triwulan (1 = aktif)')
on conflict (kunci) do nothing;

create or replace function public.fn_nama_tahap(p text)
returns text language sql immutable as $$
  select case p when 'REKTOR' then 'Rektor' when 'WAREK2' then 'Wakil Rektor II' when 'KARO' then 'Kepala Biro'
                when 'KATIM' then 'Ketua Tim Perencanaan' when 'PERIKSA' then 'Pemeriksaan' when 'VERIF' then 'Persetujuan Super admin'
                else coalesce(p, '') end
$$;

-- jenjang disposisi yang berlaku: urutan dari pengaturan; jenjang tanpa pejabat aktif dilewati
create or replace function public.fn_alur()
returns text[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(j order by o), '{}')
    from unnest(string_to_array(coalesce((select nilai from public.pengaturan where kunci = 'ALUR_DISPOSISI'), ''), ',')) with ordinality as x(j, o)
   where btrim(j) in ('REKTOR', 'WAREK2', 'KARO', 'KATIM')
     and exists (select 1 from public.pengguna g where g.aktif and g.jabatan = btrim(x.j))
$$;
create or replace function public.fn_tahap_berikut(p_tahap text)
returns text language plpgsql stable security definer set search_path = public as $$
declare a text[] := public.fn_alur(); i int;
begin
  if p_tahap is null then return coalesce(a[1], 'PERIKSA'); end if;
  i := array_position(a, p_tahap);
  if i is null or i >= coalesce(array_length(a, 1), 0) then return 'PERIKSA'; end if;
  return a[i + 1];
end $$;
-- untuk tampilan: jenjang disposisi + jumlah pejabat aktif per jabatan
create or replace function public.alur_disposisi()
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'atur', coalesce((select nilai from public.pengaturan where kunci = 'ALUR_DISPOSISI'), ''),
    'aktif', to_jsonb(public.fn_alur()),
    'pejabat', coalesce((select jsonb_object_agg(jabatan, n) from (select jabatan, count(*) n from public.pengguna where aktif and jabatan <> '' group by 1) z), '{}'::jsonb),
    'triwulan', coalesce((select nilai from public.pengaturan where kunci = 'PERIODE_TRIWULAN'), '1') = '1')
  where public.fn_peran() <> ''
$$;

-- periode revisi: triwulan otomatis (tanggal 1–7 Januari/April/Juli/Oktober, WIT) atau periode khusus
create or replace function public.fn_periode_triwulan(p_tahun integer)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select nilai from public.pengaturan where kunci = 'PERIODE_TRIWULAN'), '1') = '1'
     and extract(year from (now() at time zone 'Asia/Jayapura'))::int = p_tahun
     and extract(month from (now() at time zone 'Asia/Jayapura'))::int in (1, 4, 7, 10)
     and extract(day from (now() at time zone 'Asia/Jayapura'))::int <= 7
$$;
create or replace function public.fn_periode_terbuka(p_tahun integer, p_kategori text, p_unit text)
returns boolean language sql stable security definer set search_path = public as $$
  select public.fn_periode_triwulan(p_tahun) or exists (
    select 1 from public.periode_revisi p
     where p.tahun = p_tahun and p.ditutup_pada is null and now() >= p.mulai and now() < p.selesai
       and (p.semua or exists (select 1 from jsonb_array_elements(p.cakupan) c
                                where c->>'kategori' = coalesce(p_kategori, '') and coalesce(c->>'unit', '') = coalesce(p_unit, ''))));
$$;

-- periode khusus: alasan wajib
create or replace function public.atur_periode_revisi(p_id bigint, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_id bigint; v_mulai timestamptz; v_selesai timestamptz; v_semua boolean; v_cak jsonb; v_nama text; v_tahun int; v_cat text;
begin
  if not public.fn_hak('periode') then raise exception 'Anda tidak memiliki hak mengatur periode revisi.'; end if;
  v_nama := btrim(coalesce(p_data->>'nama', ''));
  v_tahun := nullif(p_data->>'tahun', '')::int;
  v_mulai := nullif(p_data->>'mulai', '')::timestamptz;
  v_selesai := nullif(p_data->>'selesai', '')::timestamptz;
  v_semua := coalesce((p_data->>'semua')::boolean, true);
  v_cak := case when v_semua then '[]'::jsonb else coalesce(p_data->'cakupan', '[]'::jsonb) end;
  v_cat := left(btrim(coalesce(p_data->>'catatan', '')), 1000);
  if length(v_nama) < 3 then raise exception 'Nama periode minimal 3 karakter.'; end if;
  if v_tahun is null then raise exception 'Tahun anggaran wajib diisi.'; end if;
  if v_mulai is null or v_selesai is null then raise exception 'Tanggal mulai dan selesai wajib diisi.'; end if;
  if v_selesai <= v_mulai then raise exception 'Tanggal selesai harus sesudah tanggal mulai.'; end if;
  if length(v_cat) < 5 then raise exception 'Alasan dibukanya periode khusus wajib diisi (mis. kebijakan internal).'; end if;
  if jsonb_typeof(v_cak) <> 'array' or (not v_semua and jsonb_array_length(v_cak) = 0) then raise exception 'Pilih minimal satu fakultas/unit.'; end if;
  if p_id is null then
    insert into public.periode_revisi (tahun, nama, mulai, selesai, semua, cakupan, catatan)
    values (v_tahun, v_nama, v_mulai, v_selesai, v_semua, v_cak, v_cat) returning id into v_id;
  else
    update public.periode_revisi
       set tahun = v_tahun, nama = v_nama, mulai = v_mulai, selesai = v_selesai, semua = v_semua, cakupan = v_cak, catatan = v_cat,
           ditutup_pada = case when v_selesai > now() then null else ditutup_pada end
     where id = p_id returning id into v_id;
    if v_id is null then raise exception 'Periode revisi tidak ditemukan.'; end if;
  end if;
  return jsonb_build_object('id', v_id);
end $$;

-- ============ cakupan pemeriksaan operator (tanpa cakupan = semua unit) ============
create or replace function public.fn_cakupan_periksa(p_uid uuid, p_kategori text, p_unit text)
returns boolean language sql stable security definer set search_path = public as $$
  select not exists (select 1 from public.pengguna_cakupan c where c.user_id = p_uid)
      or exists (select 1 from public.pengguna_cakupan c where c.user_id = p_uid and c.kategori = p_kategori
                   and (c.unit = '' or c.unit = coalesce(p_unit, '')));
$$;

-- ============ Kelola Pengguna: jabatan + cakupan untuk hak periksa ============
drop function if exists public.simpan_pengguna(uuid, text, boolean, text, jsonb, text[]);
create or replace function public.simpan_pengguna(p_id uuid, p_peran text, p_aktif boolean, p_keterangan text,
                                                  p_cakupan jsonb default '[]'::jsonb, p_hak text[] default '{}'::text[], p_jabatan text default '')
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_hak text[]; v_jab text := coalesce(btrim(p_jabatan), '');
begin
  if not public.fn_superadmin() then raise exception 'Hanya Super admin yang boleh mengubah pengguna.'; end if;
  if p_peran not in ('PERENCANAAN', 'ADMIN', 'PIMPINAN', 'UNIT') then raise exception 'Peran tidak dikenal.'; end if;
  if p_id = auth.uid() then raise exception 'Tidak bisa menurunkan atau menonaktifkan akun sendiri.'; end if;
  if v_jab not in ('', 'REKTOR', 'WAREK2', 'KARO', 'KATIM') then raise exception 'Jabatan tidak dikenal.'; end if;
  if v_jab <> '' and p_peran not in ('PIMPINAN', 'PERENCANAAN') then raise exception 'Jabatan disposisi hanya untuk peran Pimpinan atau Admin perencanaan.'; end if;
  v_hak := case when p_peran in ('PERENCANAAN', 'ADMIN') then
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
  if p_peran = 'UNIT' or (p_peran in ('PERENCANAAN', 'ADMIN') and ('usulan' = any (v_hak) or 'periksa' = any (v_hak)) and not 'satker' = any (v_hak)) then
    insert into public.pengguna_cakupan (user_id, kategori, unit)
    select p_id, c.kategori, coalesce(c.unit, '')
      from jsonb_to_recordset(coalesce(p_cakupan, '[]'::jsonb)) as c(kategori text, unit text)
     where c.kategori in ('Fakultas', 'Rektorat')
    on conflict do nothing;
  end if;
  return jsonb_build_object('id', p_id, 'status', 'disimpan', 'hak', to_jsonb(v_hak), 'jabatan', v_jab);
end $$;

-- ============ pemeriksaan aturan revisi ============
create or replace function public.periksa_usulan(p_id bigint)
returns jsonb language plpgsql stable security definer set search_path = public as $$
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
  if v_peran in ('PERENCANAAN', 'ADMIN') and exists (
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
end $$;

-- Validasi (tombol di fakultas): periksa ulang & simpan hasilnya
create or replace function public.validasi_usulan(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u record; h jsonb;
begin
  select * into u from public.usulan_revisi x where x.id = p_id
     and (x.dibuat_oleh = auth.uid() or public.fn_superadmin() or public.fn_semua() or (x.kategori is not null and public.fn_boleh(x.kategori, x.unit)));
  if not found then raise exception 'Usulan tidak ditemukan.'; end if;
  h := public.periksa_usulan(p_id);
  if u.status in ('draf', 'dikembalikan') then
    update public.usulan_revisi set hasil_periksa = h where id = p_id;
  end if;
  return h;
end $$;

-- ============ Approve & Kirim (fakultas) → disposisi pimpinan ============
create or replace function public.kirim_usulan(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u record; v_akhir record; v_wajib boolean; h jsonb; j text[]; v_kurang text[] := '{}'; x text; v_tahap text; v_at jsonb;
begin
  select * into u from public.usulan_revisi where id = p_id and (dibuat_oleh = auth.uid() or public.fn_superadmin());
  if not found then raise exception 'Usulan tidak ditemukan atau bukan milik Anda.'; end if;
  if not u.histori then raise exception 'Usulan ini dibuat dengan formulir lama; ajukan lewat formulir usulan.'; end if;
  if u.status not in ('draf', 'dikembalikan') then raise exception 'Usulan ini sudah dikirim.'; end if;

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
end $$;

-- ============ disposisi pimpinan ============
create or replace function public.disposisi_usulan(p_id bigint, p_aksi text, p_catatan text, p_izin boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u record; v_jab text; v_cat text := left(coalesce(btrim(p_catatan), ''), 2000); v_ke text; h jsonb; v_atas boolean; v_email text;
begin
  select * into u from public.usulan_revisi where id = p_id for update;
  if not found then raise exception 'Usulan tidak ditemukan.'; end if;
  if u.status <> 'diajukan' or coalesce(u.tahap, '') not in ('REKTOR', 'WAREK2', 'KARO', 'KATIM') then
    raise exception 'Usulan ini tidak sedang dalam tahap disposisi.';
  end if;
  select jabatan, email into v_jab, v_email from public.pengguna where id = auth.uid() and aktif;
  v_atas := coalesce(v_jab, '') <> u.tahap;
  if v_atas and not public.fn_superadmin() then
    raise exception 'Usulan ini sedang di meja %. Disposisi hanya dapat dilakukan %.', public.fn_nama_tahap(u.tahap), public.fn_nama_tahap(u.tahap);
  end if;

  if p_aksi = 'kembalikan' then
    if length(v_cat) < 3 then raise exception 'Catatan wajib diisi saat mengembalikan usulan ke fakultas.'; end if;
    update public.usulan_revisi set status = 'dikembalikan', tahap = null, tahap_sejak = null, izin_dibatasi = null, aturan = null, diubah_pada = now() where id = p_id;
    insert into public.usulan_disposisi (usulan_id, tahap, aksi, ke, catatan, email, atas_nama) values (p_id, u.tahap, 'kembalikan', 'Fakultas/unit', v_cat, coalesce(v_email, ''), v_atas);
    perform public.fn_log_usulan(p_id, 'dikembalikan', 'Dikembalikan ' || public.fn_nama_tahap(u.tahap) || case when v_atas then ' (atas nama, oleh Super admin)' else '' end || ' — ' || v_cat);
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
    case when v_atas then ' (atas nama, oleh Super admin)' else '' end ||
    case when coalesce(p_izin, false) and u.tahap = 'KATIM' then ' · pergeseran dibatasi diizinkan' else '' end ||
    case when v_cat <> '' then ' — ' || v_cat else '' end);
  return jsonb_build_object('id', p_id, 'status', 'diajukan', 'tahap', v_ke);
end $$;

-- ============ pemeriksaan & persetujuan ============
create or replace function public.proses_usulan(p_id bigint, p_aksi text, p_catatan text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u record; h jsonb; v_baru text; v_tahap text; v_cat text := coalesce(btrim(p_catatan), ''); v_sa boolean := public.fn_superadmin();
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
    if not v_op then raise exception 'Anda belum diizinkan Super admin memeriksa usulan unit ini.'; end if;
    if v_tahap <> 'PERIKSA' then raise exception 'Usulan ini sudah diverifikasi.'; end if;
    update public.usulan_revisi set tahap = 'VERIF', tahap_sejak = now(), diverifikasi_oleh = coalesce(v_email, ''), hasil_periksa = h, diubah_pada = now() where id = p_id;
    perform public.fn_log_usulan(p_id, 'diverifikasi', v_cat);
    return jsonb_build_object('id', p_id, 'status', 'diajukan', 'tahap', 'VERIF');
  elsif p_aksi = 'setujui' then
    if not v_sa then raise exception 'Persetujuan usulan revisi hanya oleh Super admin.'; end if;
    v_baru := 'disetujui';
    if u.dibuat_oleh = auth.uid() then v_cat := 'Divalidasi oleh pembuat usulan' || case when v_cat <> '' then ' — ' || v_cat else '' end; end if;
  elsif p_aksi = 'kembalikan' then
    if length(v_cat) < 3 then raise exception 'Catatan perbaikan wajib diisi saat mengembalikan usulan.'; end if;
    if u.status = 'disetujui' then
      if not v_sa then raise exception 'Membatalkan persetujuan hanya oleh Super admin.'; end if;
      v_cat := 'Persetujuan dibatalkan — ' || v_cat;
    elsif u.status = 'diajukan' and v_tahap in ('PERIKSA', 'VERIF') then
      if not (v_sa or (v_op and v_tahap = 'PERIKSA')) then raise exception 'Anda tidak berhak mengembalikan usulan ini.'; end if;
      v_cat := 'Un-approve (' || case when v_sa then 'Super admin' else 'operator' end || ') — ' || v_cat;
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
end $$;

-- usulan lama yang masih Diajukan tanpa tahap: langsung di tahap pemeriksaan
update public.usulan_revisi set tahap = 'PERIKSA', tahap_sejak = coalesce(diajukan_pada, diubah_pada) where status = 'diajukan' and tahap is null;

grant execute on function public.atur_aturan_revisi(text, text), public.alur_disposisi(), public.validasi_usulan(bigint),
  public.disposisi_usulan(bigint, text, text, boolean), public.simpan_pengguna(uuid, text, boolean, text, jsonb, text[], text) to authenticated;

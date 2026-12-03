-- Tahap 2: DIPA Usulan (buku besar revisi per periode)
--   Dibentuk saat Super admin membuka periode revisi; berisi seluruh DIPA satker.
--   Anggaran fakultas terkunci (tampil DIPA asli + draf fakultas); Super admin merevisi unit non-fakultas.
--   Selesai & Kunci: usulan fakultas yang disetujui digabung, pagu harus seimbang per sumber dana.
--   Input SAKTI, selesai, dan penolakan Kanwil pada DIPA Usulan ikut mengubah usulan fakultas di dalamnya.

alter table public.usulan_revisi add column if not exists gabungan boolean not null default false;
alter table public.usulan_revisi add column if not exists periode_id bigint references public.periode_revisi(id) on delete set null;
alter table public.usulan_revisi add column if not exists gabungan_id bigint references public.usulan_revisi(id) on delete set null;
alter table public.periode_revisi add column if not exists usulan_id bigint references public.usulan_revisi(id) on delete set null;
create index if not exists usulan_revisi_gabungan_id on public.usulan_revisi (gabungan_id);

-- periode triwulan tidak lagi terbuka otomatis: Super admin membuka periode (tanggal terisi otomatis)
update public.pengaturan set nilai = '0' where kunci = 'PERIODE_TRIWULAN';

-- log: aksi 'digabung'
-- (tidak ada batasan aksi pada usulan_revisi_log)

-- ============ helper: susun ulang baris semula → menjadi dari salinan ============
create or replace function public.fn_susun_baris(p_id bigint)
returns int language plpgsql security definer set search_path = public as $$
declare u record; v_n int;
begin
  select * into u from public.usulan_revisi where id = p_id;
  drop table if exists pg_temp._bs;
  create temp table _bs on commit drop as
  select * from public.anggaran where versi_id = u.versi_id and (u.kategori is null or (kategori = u.kategori and unit is not distinct from u.unit));
  delete from public.usulan_revisi_baris where usulan_id = p_id;
  insert into public.usulan_revisi_baris (usulan_id, urutan, aksi, anggaran_id, prog, keg, kro, ro, komp, sub, akun, sumber, kategori, unit,
                                          judul, judul2, uraian, s_volume, s_satuan, s_harga, s_jumlah, m_volume, m_satuan, m_harga, m_jumlah, blokir, m_blokir)
  select p_id, row_number() over (order by x.ur, x.aksi), x.aksi, x.aid, x.prog, x.keg, x.kro, x.ro, x.komp, x.sub, x.akun, x.sumber, x.kategori, x.unit,
         x.judul, x.judul2, x.uraian, x.sv, x.ss, x.sh, x.sj, x.mv, x.ms, x.mh, x.mj, x.blokir, x.mblokir
    from (
      select s.urutan ur, 'ubah' aksi, b.id aid, s.prog, s.keg, s.kro, s.ro, s.komp, s.sub, s.akun, s.sumber, s.kategori, s.unit, s.judul, s.judul2, s.uraian,
             b.volume sv, b.satuan ss, b.harga sh, b.jumlah sj, s.volume mv, s.satuan ms, s.harga mh, s.jumlah mj, b.blokir, s.blokir mblokir
        from public.usulan_salinan s join _bs b on b.id = s.anggaran_id
       where s.usulan_id = p_id and s.sub = b.sub and s.akun = b.akun
         and (s.volume is distinct from b.volume or s.harga is distinct from b.harga or s.satuan <> b.satuan or s.uraian <> b.uraian
              or s.judul <> b.judul or s.judul2 <> b.judul2 or s.jumlah <> b.jumlah or s.sub_n is distinct from b.sub_n
              or s.blokir is distinct from b.blokir)
      union all
      select s.urutan, 'tambah', null, s.prog, s.keg, s.kro, s.ro, s.komp, s.sub, s.akun, s.sumber, s.kategori, s.unit, s.judul, s.judul2, s.uraian,
             null, '', null, 0, s.volume, s.satuan, s.harga, s.jumlah, false, s.blokir
        from public.usulan_salinan s left join _bs b on b.id = s.anggaran_id
       where s.usulan_id = p_id and (s.anggaran_id is null or s.sub <> b.sub or s.akun <> b.akun)
      union all
      select b.urutan, 'hapus', b.id, b.prog, b.keg, b.kro, b.ro, b.komp, b.sub, b.akun, b.sumber, b.kategori, b.unit, b.judul, b.judul2, b.uraian,
             b.volume, b.satuan, b.harga, b.jumlah, null, '', null, 0, b.blokir, null
        from _bs b
       where not exists (select 1 from public.usulan_salinan s where s.usulan_id = p_id and s.anggaran_id = b.id and s.sub = b.sub and s.akun = b.akun)
    ) x;
  get diagnostics v_n = row_count;
  update public.usulan_revisi set pagu_usulan = (select coalesce(sum(jumlah), 0) from public.usulan_salinan where usulan_id = p_id), diubah_pada = now() where id = p_id;
  return v_n;
end $$;

-- helper: kembalikan anggaran fakultas pada DIPA Usulan ke DIPA asli
create or replace function public.fn_pulihkan_fakultas(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v_versi bigint;
begin
  select versi_id into v_versi from public.usulan_revisi where id = p_id;
  delete from public.usulan_salinan where usulan_id = p_id and kategori = 'Fakultas';
  insert into public.usulan_salinan (usulan_id, anggaran_id, urutan, prog, prog_n, keg, keg_n, kro, kro_n, ro, ro_n, komp, komp_n,
                                     sub, sub_n, akun, akun_n, sumber, kategori, unit, judul, judul2, uraian, volume, satuan, harga, jumlah, blokir)
  select p_id, x.id, x.urutan, x.prog, x.prog_n, x.keg, x.keg_n, x.kro, x.kro_n, x.ro, x.ro_n, x.komp, x.komp_n,
         x.sub, x.sub_n, x.akun, x.akun_n, x.sumber, x.kategori, x.unit, x.judul, x.judul2, x.uraian, x.volume, x.satuan, x.harga, x.jumlah, x.blokir
    from public.anggaran x where x.versi_id = v_versi and x.kategori = 'Fakultas';
end $$;

-- ============ membentuk DIPA Usulan (dipanggil saat periode revisi dibuka) ============
create or replace function public.fn_bentuk_dipa_usulan(p_tahun integer, p_periode bigint)
returns bigint language plpgsql security definer set search_path = public as $$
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
  select id into v_sa from public.pengguna where peran = 'SUPERADMIN' and aktif order by dibuat_pada limit 1;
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
end $$;

-- ============ periode revisi: dibuka Super admin → DIPA Usulan terbentuk ============
create or replace function public.atur_periode_revisi(p_id bigint, p_data jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_id bigint; v_mulai timestamptz; v_selesai timestamptz; v_semua boolean; v_cak jsonb; v_nama text; v_tahun int; v_cat text; v_g bigint;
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
  if length(v_cat) < 5 then raise exception 'Alasan / keterangan periode revisi wajib diisi.'; end if;
  if jsonb_typeof(v_cak) <> 'array' or (not v_semua and jsonb_array_length(v_cak) = 0) then raise exception 'Pilih minimal satu fakultas/unit.'; end if;
  if p_id is null then
    insert into public.periode_revisi (tahun, nama, mulai, selesai, semua, cakupan, catatan)
    values (v_tahun, v_nama, v_mulai, v_selesai, v_semua, v_cak, v_cat) returning id into v_id;
    v_g := public.fn_bentuk_dipa_usulan(v_tahun, v_id);
    update public.periode_revisi set usulan_id = v_g where id = v_id;
  else
    update public.periode_revisi
       set tahun = v_tahun, nama = v_nama, mulai = v_mulai, selesai = v_selesai, semua = v_semua, cakupan = v_cak, catatan = v_cat,
           ditutup_pada = case when v_selesai > now() then null else ditutup_pada end
     where id = p_id returning id, usulan_id into v_id, v_g;
    if v_id is null then raise exception 'Periode revisi tidak ditemukan.'; end if;
  end if;
  return jsonb_build_object('id', v_id, 'usulan_id', v_g, 'judul', (select judul from public.usulan_revisi where id = v_g));
end $$;

create or replace function public.hapus_periode_revisi(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare p record;
begin
  if not public.fn_hak('periode') then raise exception 'Anda tidak memiliki hak mengatur periode revisi.'; end if;
  select * into p from public.periode_revisi where id = p_id and mulai > now();
  if not found then raise exception 'Hanya periode yang belum dimulai yang dapat dihapus. Periode yang sudah berjalan cukup ditutup.'; end if;
  delete from public.periode_revisi where id = p_id;
  -- DIPA Usulan yang dibentuk periode ini ikut dihapus bila masih kosong (belum diubah & belum ada usulan fakultas)
  delete from public.usulan_revisi g where g.id = p.usulan_id and g.gabungan and g.status = 'draf'
     and not exists (select 1 from public.usulan_revisi_baris b where b.usulan_id = g.id)
     and not exists (select 1 from public.periode_revisi q where q.usulan_id = g.id)
     and not exists (select 1 from public.usulan_revisi x where x.versi_id = g.versi_id and x.histori and not x.gabungan and x.kategori is not null);
  return jsonb_build_object('id', p_id, 'dihapus', true);
end $$;

-- ============ anggota DIPA Usulan yang sudah dikunci: status dikelola lewat DIPA Usulan ============
create or replace function public.fn_jaga_anggota_gabungan()
returns trigger language plpgsql as $$
begin
  if coalesce(current_setting('lantera.gabungan', true), '') = '1' then return coalesce(new, old); end if;
  if tg_op = 'DELETE' then
    if old.gabungan_id is not null then raise exception 'Usulan ini sudah masuk DIPA Usulan yang dikunci dan tidak dapat dihapus.'; end if;
    return old;
  end if;
  if old.gabungan_id is not null and new.status is distinct from old.status then
    raise exception 'Usulan ini sudah masuk DIPA Usulan yang dikunci. Statusnya mengikuti DIPA Usulan (buka kunci DIPA Usulan bila perlu diperbaiki).';
  end if;
  return new;
end $$;
drop trigger if exists usulan_jaga_gabungan on public.usulan_revisi;
create trigger usulan_jaga_gabungan before update or delete on public.usulan_revisi for each row execute function public.fn_jaga_anggota_gabungan();

-- ============ Selesai & Kunci ============
create or replace function public.kunci_dipa_usulan(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u record; m record; v_tunggu text; v_beda text; v_n int := 0; h jsonb; v_lewat text;
begin
  if not public.fn_superadmin() then raise exception 'DIPA Usulan hanya dapat dikunci Super admin.'; end if;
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
end $$;

create or replace function public.buka_kunci_dipa_usulan(p_id bigint, p_catatan text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u record; m record; v_cat text := coalesce(btrim(p_catatan), '');
begin
  if not public.fn_superadmin() then raise exception 'Kunci DIPA Usulan hanya dapat dibuka Super admin.'; end if;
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
end $$;

-- ============ input SAKTI, selesai, ditolak Kanwil: DIPA Usulan membawa usulan fakultas di dalamnya ============
create or replace function public.catat_no_revisi(p_id bigint, p_no text, p_catatan text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u record; m record;
begin
  if not public.fn_hak('sakti') then raise exception 'Anda tidak memiliki hak mencatat No. Revisi SAKTI dan menyelesaikan usulan.'; end if;
  select * into u from public.usulan_revisi where id = p_id;
  if not found then raise exception 'Usulan tidak ditemukan.'; end if;
  if u.gabungan_id is not null then raise exception 'Usulan ini sudah masuk DIPA Usulan; catat No. Revisi pada DIPA Usulan.'; end if;
  if u.status not in ('disetujui', 'diinput_sakti') then raise exception 'No. Revisi hanya dicatat untuk usulan yang sudah disetujui.'; end if;
  if coalesce(length(btrim(p_no)), 0) < 3 then raise exception 'Isi No. Revisi SAKTI, mis. 2026.307740.015.'; end if;
  perform set_config('lantera.gabungan', '1', true);
  update public.usulan_revisi set status = 'diinput_sakti', no_revisi = btrim(p_no), diubah_pada = now() where id = p_id;
  perform public.fn_log_usulan(p_id, 'diinput_sakti', 'No. Revisi ' || btrim(p_no) || case when coalesce(btrim(p_catatan), '') <> '' then ' — ' || btrim(p_catatan) else '' end);
  for m in select id, status from public.usulan_revisi where gabungan_id = p_id loop
    update public.usulan_revisi set status = 'diinput_sakti', no_revisi = btrim(p_no), diubah_pada = now() where id = m.id;
    if m.status <> 'diinput_sakti' then perform public.fn_log_usulan(m.id, 'diinput_sakti', 'Bersama ' || u.judul || ' · No. Revisi ' || btrim(p_no)); end if;
  end loop;
  return jsonb_build_object('id', p_id, 'status', 'diinput_sakti');
end $$;

create or replace function public.selesaikan_usulan(p_id bigint, p_catatan text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u record; m record;
begin
  if not public.fn_hak('sakti') then raise exception 'Anda tidak memiliki hak mencatat No. Revisi SAKTI dan menyelesaikan usulan.'; end if;
  select * into u from public.usulan_revisi where id = p_id;
  if not found then raise exception 'Usulan tidak ditemukan.'; end if;
  if u.gabungan_id is not null then raise exception 'Usulan ini sudah masuk DIPA Usulan; selesaikan lewat DIPA Usulan.'; end if;
  if u.status <> 'diinput_sakti' then raise exception 'Usulan diselesaikan setelah diinput ke SAKTI.'; end if;
  perform set_config('lantera.gabungan', '1', true);
  update public.usulan_revisi set status = 'selesai', diubah_pada = now() where id = p_id;
  perform public.fn_log_usulan(p_id, 'selesai', p_catatan);
  for m in select id from public.usulan_revisi where gabungan_id = p_id loop
    update public.usulan_revisi set status = 'selesai', diubah_pada = now() where id = m.id;
    perform public.fn_log_usulan(m.id, 'selesai', 'Bersama ' || u.judul);
  end loop;
  return jsonb_build_object('id', p_id, 'status', 'selesai');
end $$;

create or replace function public.buka_kembali_usulan(p_id bigint, p_catatan text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u record; m record; v_lain text; v_cat text := coalesce(btrim(p_catatan), '');
begin
  if not public.fn_hak('setujui') then raise exception 'Membuka kembali usulan memerlukan hak menyetujui usulan.'; end if;
  select * into u from public.usulan_revisi where id = p_id for update;
  if not found then raise exception 'Usulan tidak ditemukan.'; end if;
  if u.gabungan_id is not null then raise exception 'Usulan ini sudah masuk DIPA Usulan; penolakan Kanwil dicatat pada DIPA Usulan.'; end if;
  if u.status <> 'diinput_sakti' then raise exception 'Hanya usulan berstatus Diinput SAKTI yang dapat dibuka kembali karena penolakan Kanwil DJPb.'; end if;
  if length(v_cat) < 3 then raise exception 'Alasan penolakan Kanwil DJPb wajib diisi.'; end if;

  if u.gabungan then
    -- DIPA Usulan ditolak: dibuka kembali untuk diperbaiki; usulan fakultas kembali Disetujui (menunggu penguncian ulang)
    perform set_config('lantera.gabungan', '1', true);
    for m in select id from public.usulan_revisi where gabungan_id = p_id loop
      update public.usulan_revisi set status = 'disetujui', gabungan_id = null, diubah_pada = now() where id = m.id;
      perform public.fn_log_usulan(m.id, 'disetujui', 'DIPA Usulan ditolak Kanwil DJPb — ' || v_cat || ' (menunggu penguncian ulang)');
    end loop;
    perform public.fn_pulihkan_fakultas(p_id);
    perform public.fn_susun_baris(p_id);
    update public.usulan_revisi set status = 'dikembalikan', diubah_pada = now() where id = p_id;
    perform public.fn_log_usulan(p_id, 'dikembalikan', 'Ditolak Kanwil DJPb — ' || v_cat ||
      case when coalesce(btrim(u.no_revisi), '') <> '' then ' (No. Revisi tercatat: ' || btrim(u.no_revisi) || ')' else '' end);
    return jsonb_build_object('id', p_id, 'status', 'dikembalikan');
  end if;

  select string_agg(x.judul || ' #' || x.id || ' (' || coalesce(nullif(x.unit, ''), x.kategori, 'satker') || ', ' || x.status || ')', ', ') into v_lain
    from public.usulan_revisi x
   where x.id <> u.id and x.tahun = u.tahun and not x.gabungan and x.status in ('draf', 'diajukan', 'dikembalikan', 'disetujui')
     and ((u.histori and u.kategori is null) or (x.histori and x.kategori is null)
          or (x.kategori = u.kategori and coalesce(x.unit, '') = coalesce(u.unit, '')));
  if v_lain is not null then
    raise exception 'Masih ada usulan revisi aktif: %. Selesaikan atau batalkan lebih dulu sebelum membuka kembali usulan ini.', v_lain;
  end if;
  update public.usulan_revisi set status = 'dikembalikan', diubah_pada = now() where id = p_id;
  perform public.fn_log_usulan(p_id, 'dikembalikan', 'Ditolak Kanwil DJPb — ' || v_cat ||
    case when coalesce(btrim(u.no_revisi), '') <> '' then ' (No. Revisi tercatat: ' || btrim(u.no_revisi) || ')' else '' end);
  return jsonb_build_object('id', p_id, 'status', 'dikembalikan');
end $$;

-- hapus: DIPA Usulan hanya bila masih draf & belum ada usulan fakultas pada putaran ini
create or replace function public.hapus_usulan(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u record;
begin
  select * into u from public.usulan_revisi where id = p_id and (dibuat_oleh = auth.uid() or public.fn_superadmin());
  if not found then raise exception 'Usulan tidak ditemukan atau bukan milik Anda.'; end if;
  if u.gabungan then
    if not public.fn_superadmin() then raise exception 'DIPA Usulan hanya dapat dihapus Super admin.'; end if;
    if u.status not in ('draf', 'dikembalikan') then raise exception 'DIPA Usulan yang sudah dikunci tidak dapat dihapus.'; end if;
    if exists (select 1 from public.usulan_revisi x where x.versi_id = u.versi_id and x.histori and not x.gabungan and x.kategori is not null and x.status <> 'selesai') then
      raise exception 'DIPA Usulan tidak dapat dihapus karena sudah ada usulan fakultas pada periode ini.';
    end if;
  elsif u.status not in ('draf', 'dikembalikan') and not public.fn_superadmin() then
    raise exception 'Usulan yang sudah diajukan tidak dapat dihapus.';
  end if;
  delete from public.usulan_revisi where id = p_id;
  return jsonb_build_object('id', p_id, 'status', 'dihapus');
end $$;

create or replace function public.simpan_salinan(p_id bigint, p_rows jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare u record; v_pagu bigint; v_n int; r record; v_unit boolean := public.fn_peran() = 'UNIT';
begin
  select * into u from public.usulan_revisi where id = p_id and (dibuat_oleh = auth.uid() or public.fn_superadmin());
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
  -- DIPA Usulan (gabungan): anggaran fakultas tidak dapat diubah Super admin; barisnya selalu DIPA asli
  -- (perubahan fakultas masuk saat Selesai & Kunci dari usulan fakultas yang disetujui)
  if u.gabungan then
    if exists (select 1 from _salinan s where s.anggaran_id is null
                 and (select b.kategori from _basis b where b.prog = s.prog and b.kro = s.kro and b.ro = s.ro and b.komp = s.komp
                       order by (b.sub = btrim(s.sub)) desc, b.urutan limit 1) = 'Fakultas') then
      raise exception 'Anggaran fakultas tidak dapat diubah dari DIPA Usulan. Perubahan fakultas masuk lewat usulan fakultas yang disetujui.';
    end if;
    delete from _salinan s using _basis b where b.id = s.anggaran_id and b.kategori = 'Fakultas';
    insert into _salinan (anggaran_id, urutan, judul, judul2, uraian, volume, satuan, harga, prog, kro, ro, komp, sub, sub_n, akun, sumber, blokir)
    select b.id, b.urutan, b.judul, b.judul2, b.uraian, b.volume, b.satuan, b.harga, b.prog, b.kro, b.ro, b.komp, b.sub, b.sub_n, b.akun, b.sumber, b.blokir
      from _basis b where b.kategori = 'Fakultas';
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

  -- tanda blokir (*) per detail: hanya Super admin / Admin perencanaan yang boleh memasang atau membuka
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

create or replace function public.buat_histori(p_versi_id bigint, p_kategori text, p_unit text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  g record;
  v_satker boolean := coalesce(p_kategori, '') = ''; v_label text;
  v_peran text := public.fn_peran(); v record; v_akhir bigint; a record;
  v_id bigint; v_no int; v_judul text; v_n int; v_pagu bigint; v_item int;
begin
  if not (v_peran = 'UNIT' or public.fn_hak('usulan')) then raise exception 'Peran Anda tidak dapat membuat usulan revisi.'; end if;
  select * into v from public.anggaran_versi where id = p_versi_id;
  if not found then raise exception 'Versi RKK (histori awal) tidak ditemukan.'; end if;
  select id into v_akhir from public.anggaran_versi where tahun = v.tahun order by posisi desc limit 1;
  if v_akhir <> v.id then raise exception 'Histori awal harus DIPA terakhir TA %. Muat ulang halaman.', v.tahun; end if;
  if v_satker then
    if not public.fn_hak('satker') then raise exception 'Anda tidak memiliki hak membentuk usulan revisi seluruh satker.'; end if;
  elsif not (case when v_peran = 'UNIT' then public.fn_boleh(p_kategori, p_unit) else public.fn_unit_usulan(p_kategori, p_unit) end) then
    raise exception 'Unit tersebut di luar cakupan Anda.';
  end if;
  v_label := case when v_satker then 'seluruh satker' else coalesce(nullif(p_unit, ''), p_kategori) end;

  select count(*), coalesce(sum(jumlah), 0) into v_item, v_pagu from public.anggaran
   where versi_id = v.id and (v_satker or (kategori = p_kategori and unit is not distinct from nullif(p_unit, '')));
  if v_item = 0 then raise exception 'Unit % tidak memiliki anggaran pada RKK ini.', v_label; end if;

  -- usulan yang sudah diinput ke SAKTI dari DIPA yang sama (RKK hasil revisinya belum diunggah) masih berjalan:
  -- revisi berikutnya harus dibentuk dari DIPA hasil revisi itu, bukan dari DIPA lama
  select id, judul, no_revisi, coalesce(nullif(unit, ''), kategori, 'seluruh satker') u into a from public.usulan_revisi
   where tahun = v.tahun and histori and status = 'diinput_sakti' and versi_id = v.id
     and (v_satker or kategori is null or (kategori = p_kategori and coalesce(unit, '') = coalesce(p_unit, '')))
   order by id desc limit 1;
  if found then
    raise exception '% (%) sudah diinput ke SAKTI%. Usulan revisi berikutnya dibentuk dari DIPA hasil revisi itu: unggah RKK DIPA – Revisi ke % di Kelola Data lebih dulu.',
      a.judul, a.u, case when coalesce(btrim(a.no_revisi), '') <> '' then ' dengan No. Revisi ' || btrim(a.no_revisi) else '' end, coalesce(v.revisi_ke, 0) + 1;
  end if;

  -- usulan seluruh satker & usulan unit tidak boleh berjalan bersamaan (mengubah item yang sama)
  if v_satker then
    select string_agg(coalesce(nullif(unit, ''), kategori, 'satker') || ' (' || status || ')', ', ') into v_label from public.usulan_revisi
     where tahun = v.tahun and not gabungan and status in ('draf', 'diajukan', 'dikembalikan', 'disetujui');
    if v_label is not null then
      raise exception 'Masih ada usulan revisi aktif: %. Selesaikan atau batalkan lebih dulu sebelum membentuk usulan seluruh satker.', v_label;
    end if;
    if exists (select 1 from public.usulan_revisi where tahun = v.tahun and gabungan and status in ('draf', 'dikembalikan', 'disetujui', 'diinput_sakti')) then
      raise exception 'Revisi seluruh satker dikerjakan di DIPA Usulan yang sedang berjalan (Pemeriksaan Revisi).';
    end if;
    v_label := 'seluruh satker';
  else
    select id, judul, status into a from public.usulan_revisi
     where tahun = v.tahun and histori and kategori is null and not gabungan and status in ('draf', 'diajukan', 'dikembalikan', 'disetujui') limit 1;
    if found then
      raise exception 'Sedang ada % untuk seluruh satker (status %). Usulan unit dapat dibentuk setelah usulan itu selesai.', a.judul, a.status;
    end if;
    select id, judul, status into a from public.usulan_revisi
     where tahun = v.tahun and kategori = p_kategori and coalesce(unit, '') = coalesce(p_unit, '')
       and status in ('draf', 'diajukan', 'dikembalikan', 'disetujui') limit 1;
    if found then
      raise exception 'Unit % masih memiliki % (status %). Selesaikan atau batalkan usulan itu lebih dulu.', v_label, a.judul, a.status;
    end if;
  end if;

  -- usulan fakultas/unit: hanya saat DIPA Usulan periode ini sudah dibentuk (periode dibuka Super admin) dan belum dikunci
  if not v_satker then
    select * into g from public.usulan_revisi where tahun = v.tahun and gabungan and versi_id = v.id and status in ('draf', 'dikembalikan') order by id desc limit 1;
    if not found and v_peran = 'UNIT' then
      if exists (select 1 from public.usulan_revisi where tahun = v.tahun and gabungan and versi_id = v.id and status in ('disetujui', 'diinput_sakti')) then
        raise exception 'DIPA Usulan periode ini sudah dikunci Super admin. Usulan baru dapat dibentuk pada periode revisi berikutnya.';
      end if;
      raise exception 'Periode revisi belum dibuka: DIPA Usulan belum dibentuk Super admin.';
    end if;
  end if;
  v_no := coalesce(v.revisi_ke, 0) + 1;
  v_judul := 'Usulan Revisi ke ' || v_no;
  select count(*) into v_n from public.usulan_revisi
   where tahun = v.tahun and coalesce(kategori, '') = coalesce(p_kategori, '') and coalesce(unit, '') = coalesce(p_unit, '') and revisi_ke = v_no;
  if v_n > 0 then v_judul := v_judul || ' (' || (v_n + 1) || ')'; end if;

  insert into public.usulan_revisi (tahun, versi_id, kategori, unit, lintas_unit, judul, alasan, histori, revisi_ke, pagu_awal, pagu_usulan, dibuat_oleh, dibuat_email)
  values (v.tahun, v.id, nullif(p_kategori, ''), nullif(p_unit, ''), v_satker, v_judul, '', true, v_no, v_pagu, v_pagu, auth.uid(),
          coalesce((select email from public.pengguna where id = auth.uid()), ''))
  returning id into v_id;
  if g.id is not null then update public.usulan_revisi set periode_id = g.periode_id where id = v_id; end if;

  insert into public.usulan_salinan (usulan_id, anggaran_id, urutan, prog, prog_n, keg, keg_n, kro, kro_n, ro, ro_n, komp, komp_n,
                                     sub, sub_n, akun, akun_n, sumber, kategori, unit, judul, judul2, uraian, volume, satuan, harga, jumlah, blokir)
  select v_id, x.id, x.urutan, x.prog, x.prog_n, x.keg, x.keg_n, x.kro, x.kro_n, x.ro, x.ro_n, x.komp, x.komp_n,
         x.sub, x.sub_n, x.akun, x.akun_n, x.sumber, x.kategori, x.unit, x.judul, x.judul2, x.uraian, x.volume, x.satuan, x.harga, x.jumlah, x.blokir
    from public.anggaran x
   where x.versi_id = v.id and (v_satker or (x.kategori = p_kategori and x.unit is not distinct from nullif(p_unit, '')));

  perform public.fn_log_usulan(v_id, 'dibuat', case when v_satker then 'Seluruh satker · ' else '' end || 'Histori awal: DIPA – Revisi ke ' || coalesce(v.revisi_ke::text, '?') ||
                                               ' (posisi ' || to_char(v.posisi, 'DD-MM-YYYY') || ')');
  return jsonb_build_object('id', v_id, 'judul', v_judul, 'item', v_item, 'pagu', v_pagu);
end;
$function$;

create or replace function public.kirim_usulan(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u record; v_akhir record; v_wajib boolean; h jsonb; j text[]; v_kurang text[] := '{}'; x text; v_tahap text; v_at jsonb;
begin
  select * into u from public.usulan_revisi where id = p_id and (dibuat_oleh = auth.uid() or public.fn_superadmin());
  if not found then raise exception 'Usulan tidak ditemukan atau bukan milik Anda.'; end if;
  if not u.histori then raise exception 'Usulan ini dibuat dengan formulir lama; ajukan lewat formulir usulan.'; end if;
  if u.status not in ('draf', 'dikembalikan') then raise exception 'Usulan ini sudah dikirim.'; end if;
  if u.gabungan then raise exception 'DIPA Usulan diselesaikan dengan tombol Selesai & Kunci, bukan dikirim.'; end if;
  if u.pembuat_peran = 'UNIT' and u.kategori is not null and not exists (
       select 1 from public.usulan_revisi g where g.tahun = u.tahun and g.gabungan and g.versi_id = u.versi_id and g.status in ('draf', 'dikembalikan')) then
    raise exception 'DIPA Usulan periode ini belum dibentuk atau sudah dikunci Super admin, sehingga usulan ini tidak dapat ikut putaran revisi ini.';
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

revoke execute on function public.fn_susun_baris(bigint), public.fn_pulihkan_fakultas(bigint), public.fn_bentuk_dipa_usulan(integer, bigint) from public, anon, authenticated;
grant execute on function public.kunci_dipa_usulan(bigint), public.buka_kunci_dipa_usulan(bigint, text) to authenticated;

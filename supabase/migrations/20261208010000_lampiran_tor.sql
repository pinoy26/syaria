-- Lampiran TOR/KAK pada pengajuan revisi: wajib untuk kegiatan baru (sub komponen baru) pada usulan fakultas/unit.
alter table public.usulan_revisi add column if not exists tor_path text not null default '';
alter table public.usulan_revisi add column if not exists tor_nama text not null default '';
alter table public.usulan_revisi add column if not exists tor_ukuran bigint not null default 0;

-- kegiatan baru = sub komponen yang belum ada di DIPA basis
create or replace function public.fn_kegiatan_baru_daftar(p_id bigint)
returns text language sql stable security definer set search_path = public as $$
  select string_agg(distinct b.sub, ', ' order by b.sub)
    from public.usulan_revisi_baris b join public.usulan_revisi u on u.id = b.usulan_id
   where b.usulan_id = p_id and b.aksi = 'tambah'
     and not exists (select 1 from public.anggaran a where a.versi_id = u.versi_id and a.prog = b.prog and a.kro = b.kro and a.ro = b.ro and a.sub = b.sub);
$$;
create or replace function public.fn_kegiatan_baru(p_id bigint)
returns boolean language sql stable security definer set search_path = public as $$
  select public.fn_kegiatan_baru_daftar(p_id) is not null;
$$;
grant execute on function public.fn_kegiatan_baru(bigint), public.fn_kegiatan_baru_daftar(bigint) to authenticated;

create or replace function public.atur_lampiran(p_id bigint, p_jenis text, p_path text, p_nama text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u record; o record; v_lama text; v_ukuran bigint; v_tipe text; v_batas bigint;
begin
  select * into u from public.usulan_revisi where id = p_id and (dibuat_oleh = auth.uid() or public.fn_superadmin());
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
end $$;

create or replace function public.kirim_usulan(p_id bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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

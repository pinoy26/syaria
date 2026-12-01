-- =====================================================================
-- Usulan baru tidak boleh dibentuk dari DIPA yang sama selama usulan dari DIPA itu sudah diinput ke SAKTI
-- tetapi RKK hasil revisinya belum diunggah (mis. Usulan Revisi ke 15 sudah diinput SAKTI → usulan berikutnya
-- menunggu RKK DIPA – Revisi ke 15). Berlaku untuk usulan seluruh satker dan usulan unit yang sama.
-- Skrip idempoten: aman dijalankan ulang.
-- =====================================================================
CREATE OR REPLACE FUNCTION public.buat_histori(p_versi_id bigint, p_kategori text, p_unit text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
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
     where tahun = v.tahun and status in ('draf', 'diajukan', 'dikembalikan', 'disetujui');
    if v_label is not null then
      raise exception 'Masih ada usulan revisi aktif: %. Selesaikan atau batalkan lebih dulu sebelum membentuk usulan seluruh satker.', v_label;
    end if;
    v_label := 'seluruh satker';
  else
    select id, judul, status into a from public.usulan_revisi
     where tahun = v.tahun and histori and kategori is null and status in ('draf', 'diajukan', 'dikembalikan', 'disetujui') limit 1;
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

  v_no := coalesce(v.revisi_ke, 0) + 1;
  v_judul := 'Usulan Revisi ke ' || v_no;
  select count(*) into v_n from public.usulan_revisi
   where tahun = v.tahun and coalesce(kategori, '') = coalesce(p_kategori, '') and coalesce(unit, '') = coalesce(p_unit, '') and revisi_ke = v_no;
  if v_n > 0 then v_judul := v_judul || ' (' || (v_n + 1) || ')'; end if;

  insert into public.usulan_revisi (tahun, versi_id, kategori, unit, lintas_unit, judul, alasan, histori, revisi_ke, pagu_awal, pagu_usulan, dibuat_oleh, dibuat_email)
  values (v.tahun, v.id, nullif(p_kategori, ''), nullif(p_unit, ''), v_satker, v_judul, '', true, v_no, v_pagu, v_pagu, auth.uid(),
          coalesce((select email from public.pengguna where id = auth.uid()), ''))
  returning id into v_id;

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

-- =====================================================================
-- Usulan yang sudah diinput ke SAKTI lalu ditolak Kanwil DJPb dapat dibuka kembali.
-- Status diinput_sakti -> dikembalikan: lembar kerja dapat diedit lagi, dikirim ulang,
-- disetujui, lalu diinput ke SAKTI seperti biasa. Alasan penolakan wajib dan tercatat di
-- riwayat; No. Revisi yang sudah dicatat tetap disimpan.
-- Skrip idempoten: aman dijalankan ulang.
-- =====================================================================
create or replace function public.buka_kembali_usulan(p_id bigint, p_catatan text)
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare u record; v_lain text; v_cat text := coalesce(btrim(p_catatan), '');
begin
  if not public.fn_hak('setujui') then raise exception 'Membuka kembali usulan memerlukan hak menyetujui usulan.'; end if;
  select * into u from public.usulan_revisi where id = p_id for update;
  if not found then raise exception 'Usulan tidak ditemukan.'; end if;
  if u.status <> 'diinput_sakti' then raise exception 'Hanya usulan berstatus Diinput SAKTI yang dapat dibuka kembali karena penolakan Kanwil DJPb.'; end if;
  if length(v_cat) < 3 then raise exception 'Alasan penolakan Kanwil DJPb wajib diisi.'; end if;

  -- bentrok: usulan aktif lain untuk unit yang sama, atau salah satunya usulan seluruh satker
  select string_agg(x.judul || ' #' || x.id || ' (' || coalesce(nullif(x.unit, ''), x.kategori, 'satker') || ', ' || x.status || ')', ', ') into v_lain
    from public.usulan_revisi x
   where x.id <> u.id and x.tahun = u.tahun and x.status in ('draf', 'diajukan', 'dikembalikan', 'disetujui')
     and ((u.histori and u.kategori is null) or (x.histori and x.kategori is null)
          or (x.kategori = u.kategori and coalesce(x.unit, '') = coalesce(u.unit, '')));
  if v_lain is not null then
    raise exception 'Masih ada usulan revisi aktif: %. Selesaikan atau batalkan lebih dulu sebelum membuka kembali usulan ini.', v_lain;
  end if;

  update public.usulan_revisi set status = 'dikembalikan', diubah_pada = now() where id = p_id;
  perform public.fn_log_usulan(p_id, 'dikembalikan', 'Ditolak Kanwil DJPb — ' || v_cat ||
    case when coalesce(btrim(u.no_revisi), '') <> '' then ' (No. Revisi tercatat: ' || btrim(u.no_revisi) || ')' else '' end);
  return jsonb_build_object('id', p_id, 'status', 'dikembalikan');
end;
$function$;

revoke all on function public.buka_kembali_usulan(bigint, text) from public, anon;
grant execute on function public.buka_kembali_usulan(bigint, text) to authenticated, service_role;

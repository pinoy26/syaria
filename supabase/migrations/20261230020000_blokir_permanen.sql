-- BLOKIR PERMANEN LINTAS REVISI: blokir ditetapkan SEKALI (mis. Revisi 14, hasil RKK − FA yang divalidasi), lalu DIBAWA
-- otomatis ke setiap revisi berikutnya pada TA yang sama (detail dipasangkan menurut sub komponen, akun, header & uraian).
-- Tidak pernah dihitung ulang dari FA. Perubahan hanya koreksi Admin Utama (wajib alasan) → versi itu menjadi titik tetap
-- baru dan nilainya ikut dibawa ke revisi berikutnya. Detail yang tidak dapat dipasangkan dicatat di blokir_tinjau.
alter table public.blokir_penetapan add column if not exists sumber text not null default 'manual';
alter table public.blokir_penetapan add column if not exists dari_versi bigint references public.anggaran_versi(id) on delete set null;
create table if not exists public.blokir_tinjau (
  id bigserial primary key,
  versi_id bigint not null references public.anggaran_versi(id) on delete cascade,
  jenis text not null,          -- hilang | baru | turun
  anggaran_id bigint,
  uraian text not null default '',
  nilai bigint not null default 0
);
alter table public.blokir_tinjau enable row level security;
drop policy if exists blokir_tinjau_lihat on public.blokir_tinjau;
create policy blokir_tinjau_lihat on public.blokir_tinjau for select to authenticated using (public.fn_peran() <> '');
grant select on public.blokir_tinjau to authenticated;

-- bawa blokir tetap dari versi p_dari ke versi p_ke (mengganti penetapan p_ke)
create or replace function public.fn_bawa_blokir(p_dari bigint, p_ke bigint)
returns int language plpgsql security definer set search_path to 'public' as $$
declare v_n int; v_rev int;
begin
  delete from public.blokir_tinjau where versi_id = p_ke;
  delete from public.blokir_tetap where versi_id = p_ke;
  delete from public.blokir_penetapan where versi_id = p_ke;
  create temp table if not exists _bl_lama (id bigint, nilai bigint, sub text, akun text, j1 text, j2 text, u text, occ int, occ2 int, uraian text, pas bigint) on commit drop;
  create temp table if not exists _bl_baru (id bigint, jumlah bigint, blokir boolean, sub text, akun text, j1 text, j2 text, u text, occ int, occ2 int, uraian text, pas bigint) on commit drop;
  delete from _bl_lama; delete from _bl_baru;
  -- semua detail bertanda * (termasuk yang blokirnya Rp 0) + detail berblokir tetap
  insert into _bl_lama select a.id, coalesce(t.nilai, 0), a.sub, a.akun, fn_norm(a.judul), fn_norm(a.judul2), fn_norm(a.uraian),
         row_number() over (partition by a.sub, a.akun, fn_norm(a.judul), fn_norm(a.judul2), fn_norm(a.uraian) order by a.urutan),
         row_number() over (partition by a.sub, a.akun, fn_norm(a.uraian) order by a.urutan), a.uraian, null
    from public.anggaran a left join public.blokir_tetap t on t.versi_id = p_dari and t.anggaran_id = a.id
   where a.versi_id = p_dari and (a.blokir or t.nilai is not null);
  insert into _bl_baru select a.id, a.jumlah, a.blokir, a.sub, a.akun, fn_norm(a.judul), fn_norm(a.judul2), fn_norm(a.uraian),
         row_number() over (partition by a.sub, a.akun, fn_norm(a.judul), fn_norm(a.judul2), fn_norm(a.uraian) order by a.urutan),
         row_number() over (partition by a.sub, a.akun, fn_norm(a.uraian) order by a.urutan), a.uraian, null
    from public.anggaran a where a.versi_id = p_ke;
  -- tahap 1: header & uraian sama (urut kemunculan)
  update _bl_lama l set pas = b.id from _bl_baru b
   where b.sub = l.sub and b.akun = l.akun and b.j1 = l.j1 and b.j2 = l.j2 and b.u = l.u and b.occ = l.occ;
  update _bl_baru b set pas = l.id from _bl_lama l where l.pas = b.id;
  -- tahap 2: header berubah, uraian sama (urut kemunculan)
  update _bl_lama l set pas = b.id from _bl_baru b
   where l.pas is null and b.pas is null and b.sub = l.sub and b.akun = l.akun and b.u = l.u and b.occ2 = l.occ2;
  update _bl_baru b set pas = l.id from _bl_lama l where l.pas = b.id and b.pas is null;
  insert into public.blokir_tetap (versi_id, anggaran_id, nilai)
  select p_ke, b.id, least(l.nilai, b.jumlah) from _bl_lama l join _bl_baru b on b.id = l.pas where least(l.nilai, b.jumlah) > 0;
  get diagnostics v_n = row_count;
  insert into public.blokir_tinjau (versi_id, jenis, anggaran_id, uraian, nilai)
  select p_ke, 'turun', b.id, b.sub || ' · ' || b.akun || ' · ' || b.uraian, l.nilai from _bl_lama l join _bl_baru b on b.id = l.pas where l.nilai > b.jumlah
  union all
  select p_ke, 'hilang', null, l.sub || ' · ' || l.akun || ' · ' || l.uraian, l.nilai from _bl_lama l where l.pas is null and l.nilai > 0
  union all
  select p_ke, 'baru', b.id, b.sub || ' · ' || b.akun || ' · ' || b.uraian, 0 from _bl_baru b where b.pas is null and b.blokir;
  select revisi_ke into v_rev from public.anggaran_versi where id = p_dari;
  insert into public.blokir_penetapan (versi_id, total, fa_posisi, oleh, catatan, sumber, dari_versi)
  values (p_ke, (select coalesce(sum(nilai), 0) from public.blokir_tetap where versi_id = p_ke), null, 'otomatis',
          'dibawa dari DIPA – Revisi ke ' || coalesce(v_rev::text, '?'), 'bawa', p_dari);
  insert into public.blokir_log (versi_id, aksi, baru, alasan, oleh)
  values (p_ke, 'bawa', (select total from public.blokir_penetapan where versi_id = p_ke), 'dari Revisi ke ' || coalesce(v_rev::text, '?'), 'otomatis');
  return v_n;
end $$;

-- rambatkan dari versi p_dari ke revisi-revisi berikutnya (TA sama) sampai bertemu titik tetap manual
create or replace function public.fn_rambat_blokir(p_dari bigint)
returns int language plpgsql security definer set search_path to 'public' as $$
declare v record; n record; v_prev bigint := p_dari; v_k int := 0;
begin
  if p_dari is null then return 0; end if;
  select * into v from public.anggaran_versi where id = p_dari;
  if not found or not exists (select 1 from public.blokir_penetapan where versi_id = p_dari) then return 0; end if;
  for n in select a.id, p.sumber from public.anggaran_versi a left join public.blokir_penetapan p on p.versi_id = a.id
            where a.tahun = v.tahun and a.posisi > v.posisi order by a.posisi loop
    exit when n.sumber = 'manual';
    perform public.fn_bawa_blokir(v_prev, n.id);
    v_prev := n.id; v_k := v_k + 1;
  end loop;
  return v_k;
end $$;

-- lepas penetapan bawaan pada revisi berikutnya (dipakai saat titik tetap dibatalkan)
create or replace function public.fn_lepas_bawaan(p_dari bigint)
returns int language plpgsql security definer set search_path to 'public' as $$
declare v record; n record; v_k int := 0;
begin
  select * into v from public.anggaran_versi where id = p_dari; if not found then return 0; end if;
  for n in select a.id, p.sumber from public.anggaran_versi a left join public.blokir_penetapan p on p.versi_id = a.id
            where a.tahun = v.tahun and a.posisi > v.posisi order by a.posisi loop
    exit when n.sumber = 'manual' or n.sumber is null;
    delete from public.blokir_tinjau where versi_id = n.id; delete from public.blokir_tetap where versi_id = n.id; delete from public.blokir_penetapan where versi_id = n.id;
    v_k := v_k + 1;
  end loop;
  return v_k;
end $$;
revoke all on function public.fn_bawa_blokir(bigint, bigint), public.fn_rambat_blokir(bigint), public.fn_lepas_bawaan(bigint) from anon, public, authenticated;

CREATE OR REPLACE FUNCTION public.tetapkan_blokir(p_versi_id bigint, p_catatan text DEFAULT ''::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v record; v_fa date; v_rkk bigint; v_fapagu bigint; v_hitung bigint; v_email text; v_n int;
begin
  if not public.fn_pengelola() then raise exception 'Blokir hanya dapat ditetapkan Admin Utama.'; end if;
  select * into v from public.anggaran_versi where id = p_versi_id;
  if not found then raise exception 'Versi RKK tidak ditemukan.'; end if;
  if exists (select 1 from public.blokir_penetapan where versi_id = p_versi_id) then raise exception 'Blokir DIPA – Revisi ke % sudah ditetapkan.', coalesce(v.revisi_ke::text, '?'); end if;
  v_fa := public.fn_fa_sezaman(p_versi_id);
  if v_fa is null then raise exception 'Belum ada data realisasi (FA) TA % untuk menghitung blokir.', v.tahun; end if;
  select coalesce(sum(jumlah), 0) into v_rkk from public.anggaran where versi_id = p_versi_id;
  select coalesce(pagu, 0) into v_fapagu from public.periode where periode = v_fa;
  select coalesce(sum(blokir), 0) into v_hitung from public.blokir_item_hitung(p_versi_id);
  if abs(v_hitung - (v_rkk - v_fapagu)) >= 1 then
    raise exception 'Blokir belum dapat ditetapkan: hasil hitung Rp % tidak sama dengan pagu RKK − pagu FA % (Rp %). Pastikan FA berasal dari versi DIPA yang sama (unggah RKK revisi bila perlu).',
      public.fn_rp(v_hitung), to_char(v_fa, 'DD-MM-YYYY'), public.fn_rp(v_rkk - v_fapagu);
  end if;
  v_email := coalesce((select email from public.pengguna where id = auth.uid()), '');
  insert into public.blokir_tetap (versi_id, anggaran_id, nilai)
  select p_versi_id, h.anggaran_id, h.blokir from public.blokir_item_hitung(p_versi_id) h where h.blokir > 0;
  get diagnostics v_n = row_count;
  insert into public.blokir_penetapan (versi_id, total, fa_posisi, oleh, catatan, sumber) values (p_versi_id, v_hitung, v_fa, v_email, coalesce(p_catatan, ''), 'manual');
  insert into public.blokir_log (versi_id, aksi, baru, alasan, oleh) values (p_versi_id, 'tetapkan', v_hitung, coalesce(p_catatan, ''), v_email);
  perform public.fn_rambat_blokir(p_versi_id);   -- bawa ke semua revisi berikutnya (sampai titik tetap manual berikutnya)
  return jsonb_build_object('versi', p_versi_id, 'total', v_hitung, 'detail', v_n, 'fa', v_fa, 'dibawa_ke', (select count(*) from public.blokir_penetapan p join public.anggaran_versi a on a.id = p.versi_id where p.dari_versi is not null and a.tahun = v.tahun and a.posisi > v.posisi));
end $function$;

CREATE OR REPLACE FUNCTION public.ubah_blokir_tetap(p_versi_id bigint, p_anggaran_id bigint, p_nilai bigint, p_alasan text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a record; v_lama bigint; v_email text;
begin
  if not public.fn_pengelola() then raise exception 'Blokir hanya dapat diubah Admin Utama.'; end if;
  if not exists (select 1 from public.blokir_penetapan where versi_id = p_versi_id) then raise exception 'Blokir versi ini belum ditetapkan.'; end if;
  if coalesce(btrim(p_alasan), '') = '' then raise exception 'Alasan perubahan blokir wajib diisi (mis. buka blokir SAKTI tanggal …).'; end if;
  select * into a from public.anggaran where id = p_anggaran_id and versi_id = p_versi_id;
  if not found then raise exception 'Detail anggaran tidak ditemukan pada versi ini.'; end if;
  if p_nilai is null or p_nilai < 0 or p_nilai > a.jumlah then raise exception 'Nilai blokir harus antara Rp 0 dan jumlah detail (Rp %).', public.fn_rp(a.jumlah); end if;
  select nilai into v_lama from public.blokir_tetap where versi_id = p_versi_id and anggaran_id = p_anggaran_id;
  if p_nilai = 0 then delete from public.blokir_tetap where versi_id = p_versi_id and anggaran_id = p_anggaran_id;
  else insert into public.blokir_tetap (versi_id, anggaran_id, nilai) values (p_versi_id, p_anggaran_id, p_nilai)
       on conflict (versi_id, anggaran_id) do update set nilai = excluded.nilai; end if;
  -- koreksi menjadikan versi ini titik tetap baru; nilai terkoreksi ikut dibawa ke revisi berikutnya
  update public.blokir_penetapan set total = (select coalesce(sum(nilai), 0) from public.blokir_tetap where versi_id = p_versi_id), sumber = 'manual' where versi_id = p_versi_id;
  delete from public.blokir_tinjau where versi_id = p_versi_id and anggaran_id = p_anggaran_id;
  v_email := coalesce((select email from public.pengguna where id = auth.uid()), '');
  insert into public.blokir_log (versi_id, anggaran_id, aksi, lama, baru, alasan, oleh) values (p_versi_id, p_anggaran_id, 'ubah', coalesce(v_lama, 0), p_nilai, btrim(p_alasan), v_email);
  perform public.fn_rambat_blokir(p_versi_id);
  return jsonb_build_object('anggaran_id', p_anggaran_id, 'lama', coalesce(v_lama, 0), 'baru', p_nilai);
end $function$;

CREATE OR REPLACE FUNCTION public.batal_penetapan_blokir(p_versi_id bigint, p_alasan text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_tot bigint;
begin
  if not public.fn_pengelola() then raise exception 'Hanya Admin Utama.'; end if;
  if coalesce(btrim(p_alasan), '') = '' then raise exception 'Alasan pembatalan wajib diisi.'; end if;
  select total into v_tot from public.blokir_penetapan where versi_id = p_versi_id;
  if not found then raise exception 'Blokir versi ini belum ditetapkan.'; end if;
  delete from public.blokir_tinjau where versi_id = p_versi_id;
  delete from public.blokir_tetap where versi_id = p_versi_id;
  delete from public.blokir_penetapan where versi_id = p_versi_id;
  -- revisi berikutnya yang membawa blokir dari versi ini ikut dibatalkan (sampai titik tetap manual berikutnya), lalu
  -- bila ada titik tetap sebelumnya, blokir dibawa ulang dari sana
  perform public.fn_lepas_bawaan(p_versi_id);
  perform public.fn_rambat_blokir((select p.versi_id from public.blokir_penetapan p join public.anggaran_versi a on a.id = p.versi_id
     join public.anggaran_versi x on x.id = p_versi_id where a.tahun = x.tahun and a.posisi < x.posisi order by a.posisi desc limit 1));
  insert into public.blokir_log (versi_id, aksi, lama, alasan, oleh) values (p_versi_id, 'batal', v_tot, btrim(p_alasan), coalesce((select email from public.pengguna where id = auth.uid()), ''));
  return jsonb_build_object('versi', p_versi_id, 'status', 'dibatalkan');
end $function$;

CREATE OR REPLACE FUNCTION public.simpan_rkk_lengkap(p_tahun integer, p_posisi date, p_nama_file text, p_rows jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_email text := coalesce((select email from public.pengguna where id = auth.uid()), '');
  v_id bigint; v_item int; v_pagu bigint; v_bintang int; v_pagu_bintang bigint; v_akun int; v_lain_n int; v_lain_s bigint; v_lain_daftar text; v_prev bigint; v_bawa int; v_tinjau int;
begin
  if not public.fn_hak('unggah') then raise exception 'Anda tidak memiliki hak mengelola data (unggah RKK/realisasi & pemetaan unit).'; end if;
  if p_tahun is null or p_tahun < 2000 or p_tahun > 2100 then raise exception 'Tahun anggaran tidak valid: %', p_tahun; end if;
  if p_posisi is null then raise exception 'Tanggal posisi RKK wajib diisi.'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then raise exception 'Tidak ada item RKK yang dikirim.'; end if;

  insert into public.anggaran_versi as v (tahun, posisi, nama_file, diunggah_oleh)
  values (p_tahun, p_posisi, coalesce(p_nama_file, ''), v_email)
  on conflict (tahun, posisi) do update
    set nama_file = excluded.nama_file, diunggah_pada = now(), diunggah_oleh = excluded.diunggah_oleh
  returning id into v_id;

  delete from public.anggaran where versi_id = v_id;

  insert into public.anggaran (versi_id, urutan, prog, prog_n, keg, keg_n, kro, kro_n, ro, ro_n, komp, komp_n,
                               sub, sub_n, akun, akun_n, sumber, kategori, unit, judul, judul2, uraian,
                               volume, satuan, harga, jumlah, blokir)
  select v_id, d.urutan, d.prog, d.prog_n, d.keg, d.keg_n, d.kro, d.kro_n, d.ro, d.ro_n, lpad(d.komp, 3, '0'), d.komp_n,
         d.sub, d.sub_n, d.akun, d.akun_n, coalesce(d.sumber, ''), u.kategori, u.unit,
         coalesce(d.judul, ''), coalesce(d.judul2, ''), d.uraian, d.volume, coalesce(d.satuan, ''), d.harga,
         coalesce(d.jumlah, 0), coalesce(d.blokir, false)
  from jsonb_to_recordset(p_rows) as d(
         urutan int, prog text, prog_n text, keg text, keg_n text, kro text, kro_n text, ro text, ro_n text,
         komp text, komp_n text, sub text, sub_n text, akun text, akun_n text, sumber text,
         judul text, judul2 text, uraian text, volume numeric, satuan text, harga numeric, jumlah bigint, blokir boolean)
  cross join lateral public.fn_unit(d.kro, d.komp, d.sub, p_tahun) u;

  -- GERBANG: setiap item wajib punya unit kerja; kode sub komponen di komponen yang dipetakan menurut huruf
  -- pertama (alokasi fakultas, mis. 062/067) wajib 2 huruf. Gagal = seluruh unggahan dibatalkan (versi lama tetap).
  select count(*), coalesce(sum(jumlah), 0), string_agg(distinct x.sub || ' ' || coalesce(x.sub_n, ''), '; ')
    into v_lain_n, v_lain_s, v_lain_daftar
    from public.anggaran x where x.versi_id = v_id and x.unit = 'Lainnya';
  if v_lain_n > 0 then
    raise exception 'RKK ditolak: % item (Rp %) belum punya unit kerja — sub komponen: %. Tambahkan aturannya di Kelola Data → Aturan unit kerja TA %, lalu unggah lagi.',
      v_lain_n, replace(to_char(v_lain_s, 'FM999,999,999,999,999'), ',', '.'), left(v_lain_daftar, 600), p_tahun;
  end if;
  select string_agg(distinct x.sub || ' ' || coalesce(x.sub_n, ''), '; ') into v_lain_daftar
    from public.anggaran x
   where x.versi_id = v_id and split_part(x.sub, '.', 2) !~ '^[A-Z]{2}$'
     and exists (select 1 from public.ref_unit r where r.tahun = public.fn_tahun_pemetaan_unit(p_tahun)
                  and r.jenis_aturan = 'HURUF_PERTAMA' and r.komponen = x.komp);
  if v_lain_daftar is not null then
    raise exception 'RKK ditolak: kode sub komponen harus 2 huruf (mis. AA) pada komponen alokasi fakultas/unit — tidak sesuai: %.', left(v_lain_daftar, 600);
  end if;

  select count(*), coalesce(sum(jumlah), 0), count(*) filter (where blokir), coalesce(sum(jumlah) filter (where blokir), 0)
    into v_item, v_pagu, v_bintang, v_pagu_bintang
    from public.anggaran where versi_id = v_id;
  update public.anggaran_versi
     set jumlah_item = v_item, pagu = v_pagu, item_blokir = v_bintang, pagu_item_blokir = v_pagu_bintang
   where id = v_id;

  -- pemetaan sumber dana tahun itu diperbarui dari RKK yang sama (menggantikan simpan_rkk)
  delete from public.ref_sumber_dana where tahun = p_tahun;
  insert into public.ref_sumber_dana (tahun, kunci, prog, kro, ro, sub, akun, sumber)
  select distinct on (k) p_tahun, k, prog, kro, ro, sub, akun, sumber
    from (select prog || '|' || kro || '|' || ro || '|' || sub || '|' || akun as k, prog, kro, ro, sub, akun, sumber
            from public.anggaran where versi_id = v_id and sumber <> '') x
   order by k;
  get diagnostics v_akun = row_count;

  -- BLOKIR PERMANEN: versi baru membawa blokir tetap dari versi sebelumnya (TA sama) — tidak dihitung ulang dari FA
  delete from public.blokir_tinjau where versi_id = v_id;
  delete from public.blokir_tetap where versi_id = v_id;
  delete from public.blokir_penetapan where versi_id = v_id;
  select p.versi_id into v_prev from public.blokir_penetapan p join public.anggaran_versi a on a.id = p.versi_id
   where a.tahun = p_tahun and a.posisi < p_posisi order by a.posisi desc limit 1;
  if v_prev is not null then
    v_bawa := public.fn_bawa_blokir(v_prev, v_id);
    perform public.fn_rambat_blokir(v_id);
    select count(*) into v_tinjau from public.blokir_tinjau where versi_id = v_id;
  end if;

  return jsonb_build_object('versi', v_id, 'tahun', p_tahun, 'posisi', p_posisi, 'jumlah_item', v_item, 'pagu', v_pagu,
                            'item_blokir', v_bintang, 'pagu_item_blokir', v_pagu_bintang, 'akun_sumber', v_akun,
                            'blokir_dari', (select revisi_ke from public.anggaran_versi where id = v_prev), 'blokir_bawa', v_bawa, 'blokir_tinjau', v_tinjau);
end;
$function$;

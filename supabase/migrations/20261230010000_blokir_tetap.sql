-- PENETAPAN BLOKIR: blokir hasil hitung (RKK − FA sezaman) ditetapkan Admin Utama menjadi angka TETAP per detail untuk
-- satu versi RKK. Setelah ditetapkan, unggahan FA berikutnya tidak mengubahnya; perubahan hanya lewat koreksi Admin Utama
-- (wajib alasan, tercatat). Mencegah kasus FA versi DIPA lain (mis. revisi belum diunggah RKK-nya) mengubah blokir.

create table if not exists public.blokir_penetapan (
  versi_id  bigint primary key references public.anggaran_versi(id) on delete cascade,
  total     bigint not null,
  fa_posisi date,
  oleh      text not null default '',
  waktu     timestamptz not null default now(),
  catatan   text not null default ''
);
create table if not exists public.blokir_tetap (
  versi_id    bigint not null references public.anggaran_versi(id) on delete cascade,
  anggaran_id bigint not null references public.anggaran(id) on delete cascade,
  nilai       bigint not null check (nilai >= 0),
  primary key (versi_id, anggaran_id)
);
create table if not exists public.blokir_log (
  id bigserial primary key, waktu timestamptz not null default now(), versi_id bigint, anggaran_id bigint,
  aksi text not null, lama bigint, baru bigint, alasan text not null default '', oleh text not null default ''
);
alter table public.blokir_penetapan enable row level security;
alter table public.blokir_tetap enable row level security;
alter table public.blokir_log enable row level security;
drop policy if exists blokir_penetapan_lihat on public.blokir_penetapan;
create policy blokir_penetapan_lihat on public.blokir_penetapan for select to authenticated using (public.fn_peran() <> '');
drop policy if exists blokir_tetap_lihat on public.blokir_tetap;
create policy blokir_tetap_lihat on public.blokir_tetap for select to authenticated using (public.fn_peran() <> '');
drop policy if exists blokir_log_lihat on public.blokir_log;
create policy blokir_log_lihat on public.blokir_log for select to authenticated using (public.fn_semua());
grant select on public.blokir_penetapan, public.blokir_tetap, public.blokir_log to authenticated;

-- 1. perhitungan lama dipertahankan dengan nama blokir_item_hitung (usulan blokir)
CREATE OR REPLACE FUNCTION public.blokir_item_hitung(p_versi_id bigint)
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
grant execute on function public.blokir_item_hitung(bigint) to authenticated;

-- 2. blokir_item: angka TETAP bila versi sudah ditetapkan; selain itu hasil hitung (bentuk keluaran sama)
create or replace function public.blokir_item(p_versi_id bigint)
returns table(anggaran_id bigint, blokir bigint, dari_rkk boolean, manual boolean, realisasi bigint)
language sql stable security definer set search_path to 'public' as $$
  select h.anggaran_id,
         case when p.versi_id is null then h.blokir else coalesce(t.nilai, 0) end::bigint,
         h.dari_rkk,
         case when p.versi_id is null then h.manual else (t.nilai is not null and not h.dari_rkk) end,
         h.realisasi
    from public.blokir_item_hitung(p_versi_id) h
    left join public.blokir_penetapan p on p.versi_id = p_versi_id
    left join public.blokir_tetap t on t.versi_id = p_versi_id and t.anggaran_id = h.anggaran_id;
$$;

-- FA sezaman suatu versi (sama dengan blokir_item_hitung)
create or replace function public.fn_fa_sezaman(p_versi_id bigint)
returns date language sql stable security definer set search_path to 'public' as $$
  with v as (select tahun, posisi from public.anggaran_versi where id = p_versi_id),
  nx as (select min(n.posisi) p from public.anggaran_versi n, v where n.tahun = v.tahun and n.posisi > v.posisi)
  select coalesce(
    (select max(p.periode) from public.periode p, v, nx where extract(year from p.periode)::int = v.tahun and p.periode >= v.posisi and (nx.p is null or p.periode < nx.p)),
    (select max(p.periode) from public.periode p, v, nx where extract(year from p.periode)::int = v.tahun and (nx.p is null or p.periode < nx.p)),
    (select max(p.periode) from public.periode p, v where extract(year from p.periode)::int = v.tahun));
$$;

-- 3. tetapkan blokir satu versi RKK (Admin Utama). Syarat: total hitung = pagu RKK − pagu FA sezaman.
create or replace function public.tetapkan_blokir(p_versi_id bigint, p_catatan text default '')
returns jsonb language plpgsql security definer set search_path to 'public' as $$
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
  insert into public.blokir_penetapan (versi_id, total, fa_posisi, oleh, catatan) values (p_versi_id, v_hitung, v_fa, v_email, coalesce(p_catatan, ''));
  insert into public.blokir_log (versi_id, aksi, baru, alasan, oleh) values (p_versi_id, 'tetapkan', v_hitung, coalesce(p_catatan, ''), v_email);
  return jsonb_build_object('versi', p_versi_id, 'total', v_hitung, 'detail', v_n, 'fa', v_fa);
end $$;

-- 4. koreksi blokir satu detail pada versi yang sudah ditetapkan (Admin Utama, wajib alasan)
create or replace function public.ubah_blokir_tetap(p_versi_id bigint, p_anggaran_id bigint, p_nilai bigint, p_alasan text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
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
  update public.blokir_penetapan set total = (select coalesce(sum(nilai), 0) from public.blokir_tetap where versi_id = p_versi_id) where versi_id = p_versi_id;
  v_email := coalesce((select email from public.pengguna where id = auth.uid()), '');
  insert into public.blokir_log (versi_id, anggaran_id, aksi, lama, baru, alasan, oleh) values (p_versi_id, p_anggaran_id, 'ubah', coalesce(v_lama, 0), p_nilai, btrim(p_alasan), v_email);
  return jsonb_build_object('anggaran_id', p_anggaran_id, 'lama', coalesce(v_lama, 0), 'baru', p_nilai);
end $$;

-- 5. batalkan penetapan (kembali ke hasil hitung), wajib alasan
create or replace function public.batal_penetapan_blokir(p_versi_id bigint, p_alasan text)
returns jsonb language plpgsql security definer set search_path to 'public' as $$
declare v_tot bigint;
begin
  if not public.fn_pengelola() then raise exception 'Hanya Admin Utama.'; end if;
  if coalesce(btrim(p_alasan), '') = '' then raise exception 'Alasan pembatalan wajib diisi.'; end if;
  select total into v_tot from public.blokir_penetapan where versi_id = p_versi_id;
  if not found then raise exception 'Blokir versi ini belum ditetapkan.'; end if;
  delete from public.blokir_tetap where versi_id = p_versi_id;
  delete from public.blokir_penetapan where versi_id = p_versi_id;
  insert into public.blokir_log (versi_id, aksi, lama, alasan, oleh) values (p_versi_id, 'batal', v_tot, btrim(p_alasan), coalesce((select email from public.pengguna where id = auth.uid()), ''));
  return jsonb_build_object('versi', p_versi_id, 'status', 'dibatalkan');
end $$;
revoke all on function public.tetapkan_blokir(bigint, text), public.ubah_blokir_tetap(bigint, bigint, bigint, text), public.batal_penetapan_blokir(bigint, text) from anon, public;
grant execute on function public.tetapkan_blokir(bigint, text), public.ubah_blokir_tetap(bigint, bigint, bigint, text), public.batal_penetapan_blokir(bigint, text), public.fn_fa_sezaman(bigint) to authenticated;

-- 6. DIPA Usulan wajib berbasis blokir yang sudah ditetapkan; blokir manual dikunci setelah penetapan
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
  -- blokir RKK dasar wajib DITETAPKAN (angka tetap, tidak berubah oleh unggahan FA berikutnya) sebelum dikunci
  if not exists (select 1 from public.blokir_penetapan where versi_id = u.versi_id) then
    raise exception 'Blokir RKK dasar (DIPA – Revisi ke %) belum ditetapkan. Tetapkan dulu di Kelola Data → Versi RKK → Cek blokir, lalu kunci DIPA Usulan.',
      coalesce((select revisi_ke::text from public.anggaran_versi where id = u.versi_id), '?');
  end if;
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

CREATE OR REPLACE FUNCTION public.atur_blokir_manual(p_anggaran_id bigint, p_nilai bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a record; v_tahun int; v_occ int; v_kunci text;
begin
  if not public.fn_hak('blokir') then raise exception 'Anda tidak memiliki hak mengatur blokir manual.'; end if;
  select * into a from public.anggaran where id = p_anggaran_id;
  if not found then raise exception 'Item anggaran tidak ditemukan.'; end if;
  if exists (select 1 from public.blokir_penetapan where versi_id = a.versi_id) then
    raise exception 'Blokir DIPA versi ini sudah ditetapkan. Ubah lewat koreksi blokir (Admin Utama, wajib alasan).';
  end if;
  if a.blokir then raise exception 'Blokir item "%" berasal dari RKK SAKTI dan dikunci.', a.uraian; end if;
  if p_nilai is not null and (p_nilai < 0 or p_nilai > a.jumlah) then
    raise exception 'Nilai blokir harus antara Rp 0 dan jumlah item (Rp %).', public.fn_rp(a.jumlah);
  end if;
  select tahun into v_tahun from public.anggaran_versi where id = a.versi_id;
  select count(*) into v_occ from public.anggaran x
   where x.versi_id = a.versi_id and x.prog = a.prog and x.kro = a.kro and x.ro = a.ro and x.sub = a.sub and x.akun = a.akun
     and public.fn_norm(x.judul) = public.fn_norm(a.judul) and public.fn_norm(x.judul2) = public.fn_norm(a.judul2)
     and public.fn_norm(x.uraian) = public.fn_norm(a.uraian) and x.urutan <= a.urutan;
  v_kunci := concat_ws('|', a.prog, a.kro, a.ro, a.sub, a.akun, public.fn_norm(a.judul), public.fn_norm(a.judul2), public.fn_norm(a.uraian), v_occ);
  if coalesce(p_nilai, 0) = 0 then
    delete from public.blokir_manual where tahun = v_tahun and kunci = v_kunci;
  else
    insert into public.blokir_manual (tahun, kunci, nilai, uraian, diatur_oleh)
    values (v_tahun, v_kunci, p_nilai, a.uraian, coalesce((select email from public.pengguna where id = auth.uid()), ''))
    on conflict (tahun, kunci) do update set nilai = excluded.nilai, uraian = excluded.uraian, diatur_oleh = excluded.diatur_oleh, diatur_pada = now();
  end if;
  return jsonb_build_object('anggaran_id', p_anggaran_id, 'nilai', coalesce(p_nilai, 0));
end;
$function$;

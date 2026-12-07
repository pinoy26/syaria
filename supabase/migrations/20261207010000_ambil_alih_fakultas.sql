-- Ambil alih anggaran fakultas di DIPA Usulan (Super admin):
--   alasan wajib; hanya bila fakultas tidak punya usulan pada putaran ini; fakultas diberi tahu lewat berita bersasaran
--   dan tidak dapat membentuk usulan selama diambil alih; dapat dilepas (anggaran kembali ke DIPA asli) sebelum dikunci.

create table if not exists public.gabungan_alih (
  usulan_id bigint not null references public.usulan_revisi(id) on delete cascade,
  kategori text not null,
  unit text not null default '',
  alasan text not null check (length(alasan) between 5 and 1000),
  oleh uuid default auth.uid(),
  email text not null default '',
  waktu timestamptz not null default now(),
  berita_id bigint references public.pengumuman(id) on delete set null,
  primary key (usulan_id, kategori, unit)
);
alter table public.gabungan_alih enable row level security;
drop policy if exists gabungan_alih_lihat on public.gabungan_alih;
create policy gabungan_alih_lihat on public.gabungan_alih for select to authenticated
  using (exists (select 1 from public.usulan_revisi u where u.id = gabungan_alih.usulan_id));
grant select on public.gabungan_alih to authenticated;

-- pulihkan anggaran fakultas ke DIPA asli: kecuali fakultas yang diambil alih
create or replace function public.fn_pulihkan_fakultas(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v_versi bigint;
begin
  select versi_id into v_versi from public.usulan_revisi where id = p_id;
  delete from public.usulan_salinan s where s.usulan_id = p_id and s.kategori = 'Fakultas'
     and not exists (select 1 from public.gabungan_alih a where a.usulan_id = p_id and a.kategori = s.kategori and a.unit = coalesce(s.unit, ''));
  insert into public.usulan_salinan (usulan_id, anggaran_id, urutan, prog, prog_n, keg, keg_n, kro, kro_n, ro, ro_n, komp, komp_n,
                                     sub, sub_n, akun, akun_n, sumber, kategori, unit, judul, judul2, uraian, volume, satuan, harga, jumlah, blokir)
  select p_id, x.id, x.urutan, x.prog, x.prog_n, x.keg, x.keg_n, x.kro, x.kro_n, x.ro, x.ro_n, x.komp, x.komp_n,
         x.sub, x.sub_n, x.akun, x.akun_n, x.sumber, x.kategori, x.unit, x.judul, x.judul2, x.uraian, x.volume, x.satuan, x.harga, x.jumlah, x.blokir
    from public.anggaran x where x.versi_id = v_versi and x.kategori = 'Fakultas'
     and not exists (select 1 from public.gabungan_alih a where a.usulan_id = p_id and a.kategori = x.kategori and a.unit = coalesce(x.unit, ''));
end $$;
revoke execute on function public.fn_pulihkan_fakultas(bigint) from public, anon, authenticated;

create or replace function public.ambil_alih_fakultas(p_id bigint, p_unit text, p_alasan text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare g record; x record; v_cat text := btrim(coalesce(p_alasan, '')); v_unit text := btrim(coalesce(p_unit, '')); v_email text; v_berita bigint;
begin
  if not public.fn_superadmin() then raise exception 'Anggaran fakultas hanya dapat diambil alih Super admin.'; end if;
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
  values ('Anggaran ' || v_unit || ' direvisi langsung oleh Super admin',
          'Pada ' || g.judul || ', anggaran ' || v_unit || ' diambil alih Super admin untuk direvisi langsung. Alasan: ' || v_cat ||
          '. Selama diambil alih, ' || v_unit || ' tidak dapat membentuk usulan revisi pada periode ini.',
          'info', false, true, now(), now() + interval '30 days', 'redaksi')
  returning id into v_berita;
  insert into public.pengumuman_sasaran (pengumuman_id, kategori, unit) values (v_berita, 'Fakultas', v_unit);
  insert into public.gabungan_alih (usulan_id, kategori, unit, alasan, email, berita_id) values (p_id, 'Fakultas', v_unit, v_cat, coalesce(v_email, ''), v_berita);
  perform public.fn_log_usulan(p_id, 'ambil_alih', 'Anggaran ' || v_unit || ' diambil alih — ' || v_cat);
  return jsonb_build_object('id', p_id, 'unit', v_unit);
end $$;

create or replace function public.lepas_alih_fakultas(p_id bigint, p_unit text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare g record; a record; v_unit text := btrim(coalesce(p_unit, ''));
begin
  if not public.fn_superadmin() then raise exception 'Hanya Super admin.'; end if;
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
end $$;

-- fakultas yang anggarannya diambil alih tidak dapat membentuk usulan pada putaran itu
create or replace function public.fn_jaga_alih()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_alasan text;
begin
  if new.gabungan or not new.histori or new.kategori is null then return new; end if;
  select x.alasan into v_alasan from public.gabungan_alih x join public.usulan_revisi g on g.id = x.usulan_id
   where g.versi_id = new.versi_id and g.status in ('draf', 'dikembalikan', 'disetujui', 'diinput_sakti')
     and x.kategori = new.kategori and x.unit = coalesce(new.unit, '') limit 1;
  if found then
    raise exception 'Anggaran % pada periode ini sedang direvisi langsung oleh Super admin (alasan: %). Usulan revisi baru tidak dapat dibentuk; hubungi Admin perencanaan.', coalesce(new.unit, new.kategori), v_alasan;
  end if;
  return new;
end $$;
drop trigger if exists usulan_jaga_alih on public.usulan_revisi;
create trigger usulan_jaga_alih before insert on public.usulan_revisi for each row execute function public.fn_jaga_alih();

-- status DIPA Usulan untuk fakultas: termasuk apakah unitnya sedang diambil alih
create or replace function public.status_dipa_usulan(p_tahun integer)
returns jsonb language sql stable security definer set search_path = public as $$
  select case when public.fn_peran() = '' then null else coalesce((
    select jsonb_build_object('ada', true, 'judul', g.judul, 'status', g.status,
                              'dikunci', g.status not in ('draf', 'dikembalikan'), 'versi_id', g.versi_id,
                              'alih', coalesce((select jsonb_agg(jsonb_build_object('unit', a.unit, 'alasan', a.alasan))
                                                  from public.gabungan_alih a
                                                 where a.usulan_id = g.id and (public.fn_peran() <> 'UNIT' or exists (
                                                   select 1 from public.pengguna_cakupan c where c.user_id = auth.uid() and c.kategori = a.kategori and (c.unit = '' or c.unit = a.unit)))), '[]'::jsonb))
      from public.usulan_revisi g
     where g.tahun = p_tahun and g.gabungan
       and g.versi_id = (select id from public.anggaran_versi where tahun = p_tahun order by posisi desc limit 1)
     order by g.id desc limit 1), jsonb_build_object('ada', false)) end
$$;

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

grant execute on function public.ambil_alih_fakultas(bigint, text, text), public.lepas_alih_fakultas(bigint, text) to authenticated;

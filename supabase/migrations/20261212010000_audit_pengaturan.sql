-- Catatan audit pengaturan (Konsol Super admin): setiap perubahan pada tabel pengaturan sistem dicatat
-- siapa, kapan, tabel/objek, aksi, serta nilai lama & baru. Hanya Super admin yang dapat membacanya;
-- tidak ada yang dapat mengubah/menghapus catatan (hanya pemicu yang menulis).

create table if not exists public.audit_pengaturan (
  id     bigserial primary key,
  waktu  timestamptz not null default now(),
  oleh   uuid,
  email  text not null default '',
  objek  text not null,            -- nama tabel
  kunci  text not null default '', -- kunci baris (mis. modul, tahun, kode, email pengguna)
  aksi   text not null,            -- tambah | ubah | hapus
  lama   jsonb,
  baru   jsonb
);
create index if not exists audit_pengaturan_waktu_idx on public.audit_pengaturan (waktu desc);
alter table public.audit_pengaturan enable row level security;
drop policy if exists audit_lihat on public.audit_pengaturan;
create policy audit_lihat on public.audit_pengaturan for select to authenticated using (public.fn_superadmin());
grant select on public.audit_pengaturan to authenticated;

create or replace function public.fn_audit_pengaturan()
returns trigger language plpgsql security definer set search_path = public as $$
declare j_lama jsonb; j_baru jsonb; v_k text; r jsonb;
begin
  if tg_op <> 'INSERT' then j_lama := to_jsonb(old); end if;
  if tg_op <> 'DELETE' then j_baru := to_jsonb(new); end if;
  r := coalesce(j_baru, j_lama);
  -- perubahan yang tidak mengubah isi (mis. hanya cap waktu) tidak dicatat
  if tg_op = 'UPDATE' and (j_lama - 'diubah_pada' - 'waktu' - 'diubah_oleh') = (j_baru - 'diubah_pada' - 'waktu' - 'diubah_oleh') then return null; end if;
  v_k := case tg_table_name
           when 'pengguna'         then coalesce(r->>'email', r->>'id')
           when 'pengguna_cakupan' then coalesce((select email from public.pengguna where id = (r->>'user_id')::uuid), r->>'user_id') || ' · ' || coalesce(r->>'kategori', '') || coalesce(' ' || nullif(r->>'unit', ''), '')
           when 'modul_akses'      then 'TA ' || (r->>'tahun') || ' · ' || (r->>'modul')
           when 'ref_unit'         then 'TA ' || (r->>'tahun') || ' · ' || (r->>'komponen') || ' ' || (r->>'kode') || ' → ' || (r->>'unit')
           when 'aturan_revisi'    then r->>'kode'
           when 'pengaturan'       then r->>'kunci'
           when 'ta_buka'          then 'TA ' || (r->>'tahun')
           else '' end;
  insert into public.audit_pengaturan (oleh, email, objek, kunci, aksi, lama, baru)
  values (auth.uid(), coalesce((select email from public.pengguna where id = auth.uid()), case when auth.uid() is null then '(sistem)' else '' end),
          tg_table_name, coalesce(v_k, ''),
          case tg_op when 'INSERT' then 'tambah' when 'UPDATE' then 'ubah' else 'hapus' end, j_lama, j_baru);
  return null;
end $$;

do $$ declare t text; begin
  foreach t in array array['pengguna', 'pengguna_cakupan', 'modul_akses', 'ref_unit', 'aturan_revisi', 'pengaturan', 'ta_buka'] loop
    execute format('drop trigger if exists audit_%1$s on public.%1$I', t);
    execute format('create trigger audit_%1$s after insert or update or delete on public.%1$I for each row execute function public.fn_audit_pengaturan()', t);
  end loop;
end $$;

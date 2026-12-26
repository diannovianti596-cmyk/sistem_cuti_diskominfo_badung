-- =====================================================================
--  SETUP LENGKAP DATABASE — Sistem Cuti Diskominfo Badung
--  Untuk project Supabase BARU: SQL Editor -> New query -> tempel -> Run.
--  Gabungan berurutan: schema.sql, migrasi.sql .. migrasi5.sql, keepalive.sql
-- =====================================================================


-- >>>>>>>>>> db/schema.sql <<<<<<<<<<
-- =====================================================================
--  Sistem Cuti Puspem Badung — skema Supabase
--  Jalankan di: Supabase Dashboard -> SQL Editor -> New query -> Run
--  Alur: Pegawai -> Kabid -> Kadis -> Kepegawaian (terbitkan surat)
--  Pendaftaran akun HANYA oleh Kepegawaian (tidak ada daftar mandiri).
-- =====================================================================

-- ---------- TABEL ----------
create table if not exists public.profiles (
  id          uuid primary key references auth.users on delete cascade,
  nip         text unique not null,
  nama        text not null,
  jabatan     text default '',
  unit        text default 'Dinas Komunikasi dan Informatika',
  hp          text default '',
  masa_kerja  text default '',
  ttd_path    text default '',   -- gambar tanda tangan pegawai (bagian VI surat)
  ttd_pos     jsonb default '{}'::jsonb,  -- ukuran & geser TTD pegawai: {w,x,y}
  role        text not null default 'pegawai' check (role in ('pegawai','kabid','kadis','kepegawaian')),
  created_at  timestamptz default now()
);

create table if not exists public.pengajuan (
  id             uuid primary key default gen_random_uuid(),
  pemohon        uuid not null references public.profiles(id) on delete cascade,
  jenis          text not null default 'Tahunan',
  alasan         text not null,
  mulai          date not null,
  selesai        date not null,
  alamat         text default '',
  telp           text default '',
  sisa_n         int  default 6,
  dokumen        jsonb default '[]'::jsonb,
  status         text not null default 'Menunggu Verifikasi Kabid'
                 check (status in (
                   'Menunggu Verifikasi Kabid','Perlu Revisi','Menunggu Verifikasi Kadis',
                   'Diteruskan ke Kepegawaian','Disetujui','Tidak Disetujui'
                 )),
  catatan_revisi text default '',
  nomor          text default '',
  tgl_ajukan     date not null default current_date,
  tgl_surat      date,
  template_snapshot jsonb,
  verifikator    uuid references public.profiles(id),  -- kepegawaian yang menerbitkan
  kabid_keputusan text default '' check (kabid_keputusan in ('','Disetujui','Ditolak')),
  kabid_oleh      uuid references public.profiles(id),
  kabid_at        timestamptz,
  kadis_keputusan text default '' check (kadis_keputusan in ('','Disetujui','Ditolak')),
  kadis_oleh      uuid references public.profiles(id),
  kadis_at        timestamptz,
  created_at     timestamptz default now(),
  updated_at     timestamptz default now()
);
-- nama constraint FK dipakai oleh query embed di frontend:
alter table public.pengajuan drop constraint if exists pengajuan_pemohon_fkey;
alter table public.pengajuan add  constraint pengajuan_pemohon_fkey
  foreign key (pemohon) references public.profiles(id) on delete cascade;

create table if not exists public.pengaturan (
  id             int primary key default 1 check (id = 1),
  pejabat_kepala jsonb default '{"jabatan":"Kepala Dinas Komunikasi dan Informatika","nama":"","nip":""}'::jsonb,
  pejabat_atasan jsonb default '{"jabatan":"Kepala Bidang Layanan E-Government","nama":"","nip":""}'::jsonb,
  nomor_format   text  default '800.1.11.4/{no}/Diskominfo',
  counter        int   default 1,
  show_legal     boolean default true,
  ttd_path       text  default '',           -- TTD Kepala Dinas / Kadis (bagian VIII)
  ttd_atasan_path text default '',           -- TTD Kepala Bidang / Kabid (bagian VII)
  cap_path       text  default '',           -- cap dinas, hanya bagian VIII (menumpuk TTD Kadis)
  legal_pos      jsonb default '{}'::jsonb,  -- offset yang diatur kepegawaian: {dinas:{x,y,w}, bidang:{x,y,w}, cap:{x,y,w}}
  template       jsonb default '{}'::jsonb   -- teks tetap surat yang bisa diedit kepegawaian
);
insert into public.pengaturan (id) values (1) on conflict (id) do nothing;

-- ---------- HELPER ----------
create or replace function public.my_role() returns text
language sql security definer stable set search_path = public as $$
  select role from public.profiles where id = auth.uid();
$$;
create or replace function public.is_kepegawaian() returns boolean
language sql security definer stable set search_path = public as $$
  select public.my_role() = 'kepegawaian';
$$;
create or replace function public.is_staff() returns boolean
language sql security definer stable set search_path = public as $$
  select public.my_role() in ('kabid','kadis','kepegawaian');
$$;

-- ---------- RLS ----------
alter table public.profiles   enable row level security;
alter table public.pengajuan  enable row level security;
alter table public.pengaturan enable row level security;

-- profiles (TIDAK ADA pendaftaran mandiri — hanya kepegawaian yang membuat akun)
drop policy if exists "profil dibaca sendiri/admin" on public.profiles;
drop policy if exists "profil dibaca sendiri/staff" on public.profiles;
create policy "profil dibaca sendiri/staff" on public.profiles
  for select using (id = auth.uid() or public.is_staff());

drop policy if exists "daftar pegawai" on public.profiles;
drop policy if exists "kepegawaian daftarkan pegawai" on public.profiles;
create policy "kepegawaian daftarkan pegawai" on public.profiles
  for insert with check (public.is_kepegawaian());

drop policy if exists "ubah profil sendiri" on public.profiles;
create policy "ubah profil sendiri" on public.profiles
  for update using (id = auth.uid())
  with check (id = auth.uid() and role = (select role from public.profiles where id = auth.uid()));

drop policy if exists "admin kelola profil" on public.profiles;
drop policy if exists "kepegawaian kelola profil" on public.profiles;
create policy "kepegawaian kelola profil" on public.profiles
  for all using (public.is_kepegawaian()) with check (public.is_kepegawaian());

-- pengajuan
drop policy if exists "pemohon baca sendiri / admin baca semua" on public.pengajuan;
drop policy if exists "pemohon baca sendiri / staff baca semua" on public.pengajuan;
create policy "pemohon baca sendiri / staff baca semua" on public.pengajuan
  for select using (pemohon = auth.uid() or public.is_staff());

drop policy if exists "pemohon buat sendiri" on public.pengajuan;
create policy "pemohon buat sendiri" on public.pengajuan
  for insert with check (pemohon = auth.uid());

drop policy if exists "pemohon perbaiki saat revisi" on public.pengajuan;
create policy "pemohon perbaiki saat revisi" on public.pengajuan
  for update using (pemohon = auth.uid() and status = 'Perlu Revisi')
  with check (pemohon = auth.uid());

drop policy if exists "admin proses pengajuan" on public.pengajuan;
drop policy if exists "staff proses pengajuan" on public.pengajuan;
create policy "staff proses pengajuan" on public.pengajuan
  for update using (public.is_staff()) with check (public.is_staff());

drop policy if exists "admin hapus pengajuan" on public.pengajuan;
drop policy if exists "kepegawaian hapus pengajuan" on public.pengajuan;
create policy "kepegawaian hapus pengajuan" on public.pengajuan
  for delete using (public.is_kepegawaian());

-- pengaturan
drop policy if exists "semua yang login baca pengaturan" on public.pengaturan;
create policy "semua yang login baca pengaturan" on public.pengaturan
  for select using (auth.role() = 'authenticated');

drop policy if exists "admin ubah pengaturan" on public.pengaturan;
drop policy if exists "kepegawaian ubah pengaturan" on public.pengaturan;
create policy "kepegawaian ubah pengaturan" on public.pengaturan
  for update using (public.is_kepegawaian()) with check (public.is_kepegawaian());

-- ---------- RPC: terbitkan nomor + setujui (atomik) — hanya Kepegawaian, ----------
-- ---------- hanya untuk pengajuan yang sudah disetujui Kadis. ----------
create or replace function public.terbitkan_cuti(p_id uuid)
returns public.pengajuan
language plpgsql security definer set search_path = public as $$
declare
  s public.pengaturan;
  n int;
  bln text;
  no_surat text;
  cur public.pengajuan;
  rec public.pengajuan;
begin
  if not public.is_kepegawaian() then
    raise exception 'Hanya Kepegawaian yang dapat menerbitkan nomor.';
  end if;

  select * into cur from public.pengajuan where id = p_id;
  if cur.status is distinct from 'Diteruskan ke Kepegawaian' then
    raise exception 'Pengajuan ini belum disetujui Kadis.';
  end if;

  select * into s from public.pengaturan where id = 1 for update;
  n := s.counter;
  bln := (array['I','II','III','IV','V','VI','VII','VIII','IX','X','XI','XII'])[extract(month from current_date)::int];

  no_surat := s.nomor_format;
  no_surat := replace(no_surat, '{no3}', lpad(n::text, 3, '0'));
  no_surat := replace(no_surat, '{no}',  n::text);
  no_surat := replace(no_surat, '{bulan}', bln);
  no_surat := replace(no_surat, '{tahun}', extract(year from current_date)::text);

  update public.pengaturan set counter = counter + 1 where id = 1;

  update public.pengajuan
     set status = 'Disetujui', nomor = no_surat, tgl_surat = current_date,
         catatan_revisi = '', verifikator = auth.uid(), updated_at = now(),
         template_snapshot = jsonb_build_object(
           'template',       coalesce(s.template, '{}'::jsonb),
           'pejabat_kepala', s.pejabat_kepala,
           'pejabat_atasan', s.pejabat_atasan,
           'ttd_path',        s.ttd_path,
           'ttd_atasan_path', s.ttd_atasan_path,
           'cap_path',        s.cap_path,
           'legal_pos',       coalesce(s.legal_pos, '{}'::jsonb),
           'show_legal',      s.show_legal)
   where id = p_id
   returning * into rec;

  return rec;
end $$;

-- ---------- STORAGE ----------
insert into storage.buckets (id, name, public) values ('legalitas','legalitas', true)  on conflict (id) do nothing;
insert into storage.buckets (id, name, public) values ('dokumen','dokumen',   true)  on conflict (id) do nothing;

drop policy if exists "legalitas dibaca publik" on storage.objects;
create policy "legalitas dibaca publik" on storage.objects
  for select using (bucket_id = 'legalitas');
drop policy if exists "admin kelola legalitas" on storage.objects;
drop policy if exists "kepegawaian kelola legalitas" on storage.objects;
create policy "kepegawaian kelola legalitas" on storage.objects
  for all using (bucket_id = 'legalitas' and public.is_kepegawaian())
  with check (bucket_id = 'legalitas' and public.is_kepegawaian());

drop policy if exists "dokumen dibaca publik" on storage.objects;
create policy "dokumen dibaca publik" on storage.objects
  for select using (bucket_id = 'dokumen');
drop policy if exists "pemohon unggah dokumen sendiri" on storage.objects;
create policy "pemohon unggah dokumen sendiri" on storage.objects
  for insert with check (bucket_id = 'dokumen' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "pemohon perbarui berkas sendiri" on storage.objects;
create policy "pemohon perbarui berkas sendiri" on storage.objects
  for update using (bucket_id = 'dokumen' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'dokumen' and (storage.foldername(name))[1] = auth.uid()::text);

-- ---------- HAK AKSES ROLE (WAJIB — kalau lewat: error 42501 "permission denied for table") ----------
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.profiles  to anon, authenticated;
grant select, insert, update, delete on public.pengajuan  to anon, authenticated;
grant select, update                 on public.pengaturan  to anon, authenticated;
grant execute on function public.my_role()              to anon, authenticated;
grant execute on function public.is_kepegawaian()       to anon, authenticated;
grant execute on function public.is_staff()             to anon, authenticated;
grant execute on function public.terbitkan_cuti(uuid)   to authenticated;

-- =====================================================================
--  PENGATURAN DASHBOARD (WAJIB sebelum aplikasi bisa dipakai)
--  Authentication -> Sign In / Providers -> Email:
--    - "Confirm email"          : OFF   (akun langsung aktif begitu Kepegawaian
--                                        mendaftarkannya; email tetap dipakai
--                                        untuk fitur "Lupa kata sandi")
--    - "Minimum password length": 4     (agar sandi pendek seperti "bagas"/"cuti" diterima)
-- =====================================================================
--  MEMBUAT AKUN KEPEGAWAIAN PERTAMA (akun berikutnya dibuat lewat
--  portal Kepegawaian -> Data Pegawai -> Tambah Pegawai)
--  1) Authentication -> Users -> Add user
--       Email: (email kepegawaian, mis. gmail),  Password: (pilih),  Auto Confirm User: ON
--  2) Salin User UID-nya, lalu jalankan (ganti nilainya):
--
--     insert into public.profiles (id, nip, nama, jabatan, unit, role)
--     values ('UID-DARI-DASHBOARD', '198701012010011001', 'Dian ...',
--             'Kepala Sub Bagian Kepegawaian', 'Dinas Komunikasi dan Informatika', 'kepegawaian');
--
--  Peran yang tersedia: pegawai, kabid, kadis, kepegawaian.
-- =====================================================================


-- >>>>>>>>>> db/migrasi.sql <<<<<<<<<<
-- =====================================================================
--  MIGRASI LENGKAP — jalankan SEKALI di Supabase SQL Editor.
--  Aman diulang. Sudah mencakup: template surat, TTD terpisah per
--  pejabat, cap, posisi TTD/cap, dan TTD + posisi milik pegawai.
--  Setelah run, tekan tombol "Reload schema" tak perlu — baris NOTIFY
--  di bawah sudah menyegarkan cache PostgREST.
-- =====================================================================

-- ---------- KOLOM BARU ----------
alter table public.pengaturan add column if not exists template         jsonb default '{}'::jsonb;
alter table public.pengaturan add column if not exists ttd_path         text  default '';   -- TTD Kepala Dinas (bagian VIII)
alter table public.pengaturan add column if not exists ttd_atasan_path  text  default '';   -- TTD Kepala Bidang (bagian VII)
alter table public.pengaturan add column if not exists cap_path         text  default '';   -- cap dinas (bagian VIII)
alter table public.pengaturan add column if not exists legal_pos        jsonb default '{}'::jsonb; -- {dinas:{x,y,w},bidang:{x,y,w},cap:{x,y,w}}
alter table public.pengaturan add column if not exists show_legal       boolean default true;

alter table public.pengajuan  add column if not exists template_snapshot jsonb;

alter table public.profiles   add column if not exists ttd_path text default '';             -- TTD pegawai (bagian VI)
alter table public.profiles   add column if not exists ttd_pos  jsonb default '{}'::jsonb;   -- {w,x,y}

update public.pengaturan set template  = '{}'::jsonb where template  is null;
update public.pengaturan set legal_pos = '{}'::jsonb where legal_pos is null;

-- ---------- IZIN: admin boleh menghapus pengajuan ----------
drop policy if exists "admin hapus pengajuan" on public.pengajuan;
create policy "admin hapus pengajuan" on public.pengajuan
  for delete using (public.is_admin());

-- ---------- IZIN STORAGE: pegawai boleh unggah ULANG (upsert) berkasnya ----------
drop policy if exists "pemohon perbarui berkas sendiri" on storage.objects;
create policy "pemohon perbarui berkas sendiri" on storage.objects
  for update using (bucket_id = 'dokumen' and (storage.foldername(name))[1] = auth.uid()::text)
  with check (bucket_id = 'dokumen' and (storage.foldername(name))[1] = auth.uid()::text);

-- ---------- RPC PENERBITAN NOMOR + SNAPSHOT ----------
create or replace function public.terbitkan_cuti(p_id uuid)
returns public.pengajuan
language plpgsql security definer set search_path = public as $$
declare
  s public.pengaturan;
  n int; bln text; no_surat text; rec public.pengajuan;
begin
  if not public.is_admin() then
    raise exception 'Hanya admin kepegawaian yang dapat menerbitkan nomor.';
  end if;

  select * into s from public.pengaturan where id = 1 for update;
  n := s.counter;
  bln := (array['I','II','III','IV','V','VI','VII','VIII','IX','X','XI','XII'])[extract(month from current_date)::int];

  no_surat := s.nomor_format;
  no_surat := replace(no_surat, '{no3}', lpad(n::text, 3, '0'));
  no_surat := replace(no_surat, '{no}',  n::text);
  no_surat := replace(no_surat, '{bulan}', bln);
  no_surat := replace(no_surat, '{tahun}', extract(year from current_date)::text);

  update public.pengaturan set counter = counter + 1 where id = 1;

  update public.pengajuan set
    status = 'Disetujui', nomor = no_surat, tgl_surat = current_date,
    catatan_revisi = '', verifikator = auth.uid(), updated_at = now(),
    template_snapshot = jsonb_build_object(
      'template',        coalesce(s.template, '{}'::jsonb),
      'pejabat_kepala',  s.pejabat_kepala,
      'pejabat_atasan',  s.pejabat_atasan,
      'ttd_path',        s.ttd_path,
      'ttd_atasan_path', s.ttd_atasan_path,
      'cap_path',        s.cap_path,
      'legal_pos',       coalesce(s.legal_pos, '{}'::jsonb),
      'show_legal',      s.show_legal
    )
  where id = p_id
  returning * into rec;

  return rec;
end $$;

grant execute on function public.terbitkan_cuti(uuid) to authenticated;

-- ---------- SEGARKAN CACHE POSTGREST ----------
notify pgrst, 'reload schema';


-- >>>>>>>>>> db/migrasi2.sql <<<<<<<<<<
-- =====================================================================
--  MIGRASI 2 — jalankan SEKALI di Supabase SQL Editor project yang
--  sudah pakai db/schema.sql lama (role pegawai/admin, status 4-nilai).
--
--  Mengubah alur cuti dari 1 tahap (admin) jadi 3 tahap:
--    Pegawai -> Kabid -> Kadis -> Kepegawaian (terbitkan surat)
--  dan MENGHAPUS pendaftaran mandiri — hanya Kepegawaian yang boleh
--  mendaftarkan akun pegawai baru.
--
--  Aman diulang.
-- =====================================================================

-- ---------- KOLOM BARU pengajuan ----------
alter table public.pengajuan add column if not exists kabid_keputusan text default '';
alter table public.pengajuan add column if not exists kabid_oleh      uuid references public.profiles(id);
alter table public.pengajuan add column if not exists kabid_at        timestamptz;
alter table public.pengajuan add column if not exists kadis_keputusan text default '';
alter table public.pengajuan add column if not exists kadis_oleh      uuid references public.profiles(id);
alter table public.pengajuan add column if not exists kadis_at        timestamptz;

-- ---------- LEPAS CONSTRAINT LAMA DULU (baru boleh isi nilai baru) ----------
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.pengajuan drop constraint if exists pengajuan_status_check;

-- ---------- DATA LAMA: 'admin' -> 'kepegawaian' ----------
update public.profiles set role = 'kepegawaian' where role = 'admin';

-- Pengajuan lama yang sudah 'Disetujui'/'Tidak Disetujui'/'Perlu Revisi' tetap
-- valid apa adanya (nilai-nilai itu masih ada di status baru). Yang masih
-- 'Menunggu Verifikasi' (tahap lama, satu pintu admin) dipetakan ke tahap
-- pertama alur baru: menunggu Kabid.
update public.pengajuan set status = 'Menunggu Verifikasi Kabid' where status = 'Menunggu Verifikasi';

-- ---------- PASANG CONSTRAINT BARU (data sudah beres, aman divalidasi) ----------
alter table public.profiles add constraint profiles_role_check
  check (role in ('pegawai','kabid','kadis','kepegawaian'));

alter table public.pengajuan add constraint pengajuan_status_check
  check (status in (
    'Menunggu Verifikasi Kabid','Perlu Revisi','Menunggu Verifikasi Kadis',
    'Diteruskan ke Kepegawaian','Disetujui','Tidak Disetujui'
  ));

alter table public.pengajuan drop constraint if exists pengajuan_kabid_keputusan_check;
alter table public.pengajuan add constraint pengajuan_kabid_keputusan_check
  check (kabid_keputusan in ('','Disetujui','Ditolak'));
alter table public.pengajuan drop constraint if exists pengajuan_kadis_keputusan_check;
alter table public.pengajuan add constraint pengajuan_kadis_keputusan_check
  check (kadis_keputusan in ('','Disetujui','Ditolak'));

-- ---------- HELPER BARU ----------
create or replace function public.my_role() returns text
language sql security definer stable set search_path = public as $$
  select role from public.profiles where id = auth.uid();
$$;
create or replace function public.is_kepegawaian() returns boolean
language sql security definer stable set search_path = public as $$
  select public.my_role() = 'kepegawaian';
$$;
create or replace function public.is_staff() returns boolean
language sql security definer stable set search_path = public as $$
  select public.my_role() in ('kabid','kadis','kepegawaian');
$$;
grant execute on function public.my_role()        to anon, authenticated;
grant execute on function public.is_kepegawaian() to anon, authenticated;
grant execute on function public.is_staff()       to anon, authenticated;

-- ---------- RLS: profiles — HAPUS pendaftaran mandiri ----------
drop policy if exists "daftar pegawai" on public.profiles;
drop policy if exists "kepegawaian daftarkan pegawai" on public.profiles;
create policy "kepegawaian daftarkan pegawai" on public.profiles
  for insert with check (public.is_kepegawaian());

drop policy if exists "profil dibaca sendiri/admin" on public.profiles;
drop policy if exists "profil dibaca sendiri/staff" on public.profiles;
create policy "profil dibaca sendiri/staff" on public.profiles
  for select using (id = auth.uid() or public.is_staff());

drop policy if exists "admin kelola profil" on public.profiles;
drop policy if exists "kepegawaian kelola profil" on public.profiles;
create policy "kepegawaian kelola profil" on public.profiles
  for all using (public.is_kepegawaian()) with check (public.is_kepegawaian());

-- ---------- RLS: pengajuan ----------
drop policy if exists "pemohon baca sendiri / admin baca semua" on public.pengajuan;
drop policy if exists "pemohon baca sendiri / staff baca semua" on public.pengajuan;
create policy "pemohon baca sendiri / staff baca semua" on public.pengajuan
  for select using (pemohon = auth.uid() or public.is_staff());

drop policy if exists "pemohon perbaiki saat revisi" on public.pengajuan;
create policy "pemohon perbaiki saat revisi" on public.pengajuan
  for update using (pemohon = auth.uid() and status = 'Perlu Revisi')
  with check (pemohon = auth.uid());

drop policy if exists "admin proses pengajuan" on public.pengajuan;
drop policy if exists "staff proses pengajuan" on public.pengajuan;
create policy "staff proses pengajuan" on public.pengajuan
  for update using (public.is_staff()) with check (public.is_staff());

drop policy if exists "admin hapus pengajuan" on public.pengajuan;
drop policy if exists "kepegawaian hapus pengajuan" on public.pengajuan;
create policy "kepegawaian hapus pengajuan" on public.pengajuan
  for delete using (public.is_kepegawaian());

-- ---------- RLS: pengaturan ----------
drop policy if exists "admin ubah pengaturan" on public.pengaturan;
drop policy if exists "kepegawaian ubah pengaturan" on public.pengaturan;
create policy "kepegawaian ubah pengaturan" on public.pengaturan
  for update using (public.is_kepegawaian()) with check (public.is_kepegawaian());

-- ---------- STORAGE ----------
drop policy if exists "admin kelola legalitas" on storage.objects;
drop policy if exists "kepegawaian kelola legalitas" on storage.objects;
create policy "kepegawaian kelola legalitas" on storage.objects
  for all using (bucket_id = 'legalitas' and public.is_kepegawaian())
  with check (bucket_id = 'legalitas' and public.is_kepegawaian());

-- ---------- RPC terbitkan_cuti: hanya Kepegawaian + wajib sudah lolos Kadis ----------
create or replace function public.terbitkan_cuti(p_id uuid)
returns public.pengajuan
language plpgsql security definer set search_path = public as $$
declare
  s public.pengaturan;
  n int; bln text; no_surat text; cur public.pengajuan; rec public.pengajuan;
begin
  if not public.is_kepegawaian() then
    raise exception 'Hanya Kepegawaian yang dapat menerbitkan nomor.';
  end if;

  select * into cur from public.pengajuan where id = p_id;
  if cur.status is distinct from 'Diteruskan ke Kepegawaian' then
    raise exception 'Pengajuan ini belum disetujui Kadis.';
  end if;

  select * into s from public.pengaturan where id = 1 for update;
  n := s.counter;
  bln := (array['I','II','III','IV','V','VI','VII','VIII','IX','X','XI','XII'])[extract(month from current_date)::int];

  no_surat := s.nomor_format;
  no_surat := replace(no_surat, '{no3}', lpad(n::text, 3, '0'));
  no_surat := replace(no_surat, '{no}',  n::text);
  no_surat := replace(no_surat, '{bulan}', bln);
  no_surat := replace(no_surat, '{tahun}', extract(year from current_date)::text);

  update public.pengaturan set counter = counter + 1 where id = 1;

  update public.pengajuan set
    status = 'Disetujui', nomor = no_surat, tgl_surat = current_date,
    catatan_revisi = '', verifikator = auth.uid(), updated_at = now(),
    template_snapshot = jsonb_build_object(
      'template',        coalesce(s.template, '{}'::jsonb),
      'pejabat_kepala',  s.pejabat_kepala,
      'pejabat_atasan',  s.pejabat_atasan,
      'ttd_path',        s.ttd_path,
      'ttd_atasan_path', s.ttd_atasan_path,
      'cap_path',        s.cap_path,
      'legal_pos',       coalesce(s.legal_pos, '{}'::jsonb),
      'show_legal',      s.show_legal
    )
  where id = p_id
  returning * into rec;

  return rec;
end $$;

grant execute on function public.terbitkan_cuti(uuid) to authenticated;

-- ---------- SEGARKAN CACHE POSTGREST ----------
notify pgrst, 'reload schema';


-- >>>>>>>>>> db/migrasi3.sql <<<<<<<<<<
-- =====================================================================
--  MIGRASI 3 — jalankan SEKALI di Supabase SQL Editor (setelah schema.sql
--  / migrasi2.sql). Aman diulang.
--
--  Alur baru (6 role, 3 jalur berdasarkan jabatan pemohon):
--    Pegawai : Pegawai -> Kabid -> Kadis -> Kepegawaian
--    Kabid   : Kabid   -> Kadis -> Kepegawaian
--    Kadis   : Kadis   -> Sekda -> Bupati -> Kepegawaian
--  Setiap tahap: unduh PDF -> TTE mandiri di layanan TTE instansi ->
--  unggah kembali PDF ber-TTE. Tolak/revisi wajib disertai keterangan.
--  Kepegawaian: periksa kelengkapan & TTE, terbitkan nomor otomatis,
--  unduh surat final, input manual ke SIMPEG, tandai Selesai.
-- =====================================================================

-- ---------- ROLE ----------
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check
  check (role in ('pegawai','kabid','kadis','sekda','bupati','kepegawaian'));

-- ---------- KOLOM BARU pengajuan ----------
alter table public.pengajuan add column if not exists jalur text not null default 'pegawai';
alter table public.pengajuan add column if not exists dokumen_tte jsonb default '[]'::jsonb; -- [{name,path,role,oleh,at}]
alter table public.pengajuan add column if not exists riwayat     jsonb default '[]'::jsonb; -- [{at,oleh,role,aksi,catatan}]
alter table public.pengajuan add column if not exists sekda_keputusan  text default '';
alter table public.pengajuan add column if not exists sekda_oleh       uuid references public.profiles(id);
alter table public.pengajuan add column if not exists sekda_at         timestamptz;
alter table public.pengajuan add column if not exists bupati_keputusan text default '';
alter table public.pengajuan add column if not exists bupati_oleh      uuid references public.profiles(id);
alter table public.pengajuan add column if not exists bupati_at        timestamptz;
alter table public.pengajuan add column if not exists simpeg_at        timestamptz;

alter table public.pengajuan drop constraint if exists pengajuan_jalur_check;
alter table public.pengajuan add constraint pengajuan_jalur_check check (jalur in ('pegawai','kabid','kadis'));

alter table public.pengajuan drop constraint if exists pengajuan_kabid_keputusan_check;
alter table public.pengajuan drop constraint if exists pengajuan_kadis_keputusan_check;
alter table public.pengajuan add constraint pengajuan_kabid_keputusan_check  check (kabid_keputusan  in ('','Disetujui','Ditolak','Revisi'));
alter table public.pengajuan add constraint pengajuan_kadis_keputusan_check  check (kadis_keputusan  in ('','Disetujui','Ditolak','Revisi'));
alter table public.pengajuan drop constraint if exists pengajuan_sekda_keputusan_check;
alter table public.pengajuan drop constraint if exists pengajuan_bupati_keputusan_check;
alter table public.pengajuan add constraint pengajuan_sekda_keputusan_check  check (sekda_keputusan  in ('','Disetujui','Ditolak','Revisi'));
alter table public.pengajuan add constraint pengajuan_bupati_keputusan_check check (bupati_keputusan in ('','Disetujui','Ditolak','Revisi'));

alter table public.pengajuan drop constraint if exists pengajuan_status_check;
alter table public.pengajuan add constraint pengajuan_status_check
  check (status in (
    'Menunggu Verifikasi Kabid','Menunggu Verifikasi Kadis',
    'Menunggu Verifikasi Sekda','Menunggu Verifikasi Bupati',
    'Diteruskan ke Kepegawaian','Disetujui','Selesai',
    'Perlu Revisi','Tidak Disetujui'
  ));

-- ---------- PEJABAT jalur Kadis (bagian VII & VIII surat) ----------
alter table public.pengaturan add column if not exists pejabat_sekda  jsonb default '{"jabatan":"Sekretaris Daerah Kabupaten Badung","nama":"","nip":""}'::jsonb;
alter table public.pengaturan add column if not exists pejabat_bupati jsonb default '{"jabatan":"Bupati Badung","nama":"","nip":""}'::jsonb;

-- ---------- Sekda & Bupati ikut "staff" (boleh baca & memproses antrean) ----------
create or replace function public.is_staff() returns boolean
language sql security definer stable set search_path = public as $$
  select public.my_role() in ('kabid','kadis','sekda','bupati','kepegawaian');
$$;

-- ---------- Terbitkan nomor (Kepegawaian, setelah seluruh persetujuan) ----------
create or replace function public.terbitkan_cuti(p_id uuid)
returns public.pengajuan
language plpgsql security definer set search_path = public as $$
declare
  s public.pengaturan; n int; bln text; no_surat text;
  cur public.pengajuan; rec public.pengajuan;
begin
  if not public.is_kepegawaian() then
    raise exception 'Hanya Kepegawaian yang dapat menerbitkan nomor.';
  end if;
  select * into cur from public.pengajuan where id = p_id;
  if cur.status is distinct from 'Diteruskan ke Kepegawaian' then
    raise exception 'Pengajuan ini belum memperoleh seluruh persetujuan.';
  end if;

  select * into s from public.pengaturan where id = 1 for update;
  n := s.counter;
  bln := (array['I','II','III','IV','V','VI','VII','VIII','IX','X','XI','XII'])[extract(month from current_date)::int];
  no_surat := s.nomor_format;
  no_surat := replace(no_surat, '{no3}', lpad(n::text, 3, '0'));
  no_surat := replace(no_surat, '{no}',  n::text);
  no_surat := replace(no_surat, '{bulan}', bln);
  no_surat := replace(no_surat, '{tahun}', extract(year from current_date)::text);
  update public.pengaturan set counter = counter + 1 where id = 1;

  update public.pengajuan
     set status = 'Disetujui', nomor = no_surat, tgl_surat = current_date,
         catatan_revisi = '', verifikator = auth.uid(), updated_at = now(),
         riwayat = coalesce(riwayat, '[]'::jsonb) || jsonb_build_array(jsonb_build_object(
           'at', now(), 'role', 'kepegawaian',
           'oleh', (select nama from public.profiles where id = auth.uid()),
           'aksi', 'Nomor surat diterbitkan: ' || no_surat, 'catatan', '')),
         template_snapshot = jsonb_build_object(
           'template',       coalesce(s.template, '{}'::jsonb),
           'pejabat_kepala', s.pejabat_kepala, 'pejabat_atasan', s.pejabat_atasan,
           'pejabat_sekda',  s.pejabat_sekda,  'pejabat_bupati', s.pejabat_bupati,
           'ttd_path', s.ttd_path, 'ttd_atasan_path', s.ttd_atasan_path, 'cap_path', s.cap_path,
           'legal_pos', coalesce(s.legal_pos, '{}'::jsonb), 'show_legal', s.show_legal)
   where id = p_id
   returning * into rec;
  return rec;
end $$;

grant execute on function public.is_staff()           to anon, authenticated;
grant execute on function public.terbitkan_cuti(uuid) to authenticated;


-- >>>>>>>>>> db/migrasi4.sql <<<<<<<<<<
-- =====================================================================
--  MIGRASI 4 — tanda tangan Sekda & Bupati (jalur cuti Kadis).
--  Persetujuan dari akun pejabat = tanda tangan; gambar TTD dibubuhkan
--  otomatis pada surat. Jalankan sekali di Supabase SQL Editor.
-- =====================================================================
alter table public.pengaturan add column if not exists ttd_sekda_path  text default '';
alter table public.pengaturan add column if not exists ttd_bupati_path text default '';

create or replace function public.terbitkan_cuti(p_id uuid)
returns public.pengajuan
language plpgsql security definer set search_path = public as $$
declare
  s public.pengaturan; n int; bln text; no_surat text;
  cur public.pengajuan; rec public.pengajuan;
begin
  if not public.is_kepegawaian() then
    raise exception 'Hanya Kepegawaian yang dapat menerbitkan nomor.';
  end if;
  select * into cur from public.pengajuan where id = p_id;
  if cur.status is distinct from 'Diteruskan ke Kepegawaian' then
    raise exception 'Pengajuan ini belum memperoleh seluruh persetujuan.';
  end if;

  select * into s from public.pengaturan where id = 1 for update;
  n := s.counter;
  bln := (array['I','II','III','IV','V','VI','VII','VIII','IX','X','XI','XII'])[extract(month from current_date)::int];
  no_surat := s.nomor_format;
  no_surat := replace(no_surat, '{no3}', lpad(n::text, 3, '0'));
  no_surat := replace(no_surat, '{no}',  n::text);
  no_surat := replace(no_surat, '{bulan}', bln);
  no_surat := replace(no_surat, '{tahun}', extract(year from current_date)::text);
  update public.pengaturan set counter = counter + 1 where id = 1;

  update public.pengajuan
     set status = 'Disetujui', nomor = no_surat, tgl_surat = current_date,
         catatan_revisi = '', verifikator = auth.uid(), updated_at = now(),
         riwayat = coalesce(riwayat, '[]'::jsonb) || jsonb_build_array(jsonb_build_object(
           'at', now(), 'role', 'kepegawaian',
           'oleh', (select nama from public.profiles where id = auth.uid()),
           'aksi', 'Nomor surat diterbitkan: ' || no_surat, 'catatan', '')),
         template_snapshot = jsonb_build_object(
           'template',       coalesce(s.template, '{}'::jsonb),
           'pejabat_kepala', s.pejabat_kepala, 'pejabat_atasan', s.pejabat_atasan,
           'pejabat_sekda',  s.pejabat_sekda,  'pejabat_bupati', s.pejabat_bupati,
           'ttd_path', s.ttd_path, 'ttd_atasan_path', s.ttd_atasan_path, 'cap_path', s.cap_path,
           'ttd_sekda_path', s.ttd_sekda_path, 'ttd_bupati_path', s.ttd_bupati_path,
           'legal_pos', coalesce(s.legal_pos, '{}'::jsonb), 'show_legal', s.show_legal)
   where id = p_id
   returning * into rec;
  return rec;
end $$;

grant execute on function public.terbitkan_cuti(uuid) to authenticated;


-- >>>>>>>>>> db/migrasi5.sql <<<<<<<<<<
-- =====================================================================
--  MIGRASI 5 — perbaikan hasil audit (2026-12-11). Jalankan sekali di
--  Supabase SQL Editor. Aman diulang.
--
--  1) Hapus pegawai yang pernah menyetujui/menerbitkan cuti gagal
--     (FK kabid_oleh/kadis_oleh/sekda_oleh/bupati_oleh/verifikator tanpa
--     ON DELETE). Sekarang kolom itu di-NULL-kan; nama pejabat tetap
--     tercatat di riwayat.
--  2) Pemohon tidak bisa lagi lewat API langsung membuat/mengirim ulang
--     pengajuan dengan status "Disetujui"/"Selesai", nomor, keputusan
--     pejabat, atau PDF ber-TTE palsu. Status awal wajib sesuai jalur.
--  3) Bucket "dokumen" tidak bisa lagi di-list oleh publik (anon bisa
--     melihat semua folder & berkas). Tautan publik tetap jalan.
-- =====================================================================

-- ---------- 1) FK pejabat -> ON DELETE SET NULL ----------
do $$
declare c record;
begin
  for c in
    select con.conname, att.attname
    from pg_constraint con
    join pg_attribute att on att.attrelid = con.conrelid and att.attnum = con.conkey[1]
    where con.conrelid = 'public.pengajuan'::regclass and con.contype = 'f'
      and con.confrelid = 'public.profiles'::regclass
      and att.attname in ('kabid_oleh','kadis_oleh','sekda_oleh','bupati_oleh','verifikator')
  loop
    execute format('alter table public.pengajuan drop constraint %I', c.conname);
    execute format('alter table public.pengajuan add constraint %I foreign key (%I) references public.profiles(id) on delete set null',
                   'pengajuan_' || c.attname || '_fkey', c.attname);
  end loop;
end $$;

-- ---------- 2) pemohon hanya boleh mengirim dalam keadaan awal ----------
drop policy if exists "pemohon buat sendiri" on public.pengajuan;
create policy "pemohon buat sendiri" on public.pengajuan
  for insert with check (
    pemohon = auth.uid() and jalur = public.my_role()
    and status = case jalur when 'pegawai' then 'Menunggu Verifikasi Kabid'
                            when 'kabid'   then 'Menunggu Verifikasi Kadis'
                            when 'kadis'   then 'Menunggu Verifikasi Sekda' end
    and coalesce(nomor,'') = '' and template_snapshot is null
    and coalesce(kabid_keputusan,'') = '' and coalesce(kadis_keputusan,'') = ''
    and coalesce(sekda_keputusan,'') = '' and coalesce(bupati_keputusan,'') = ''
    and jsonb_array_length(coalesce(dokumen_tte,'[]'::jsonb)) = 0);

drop policy if exists "pemohon perbaiki saat revisi" on public.pengajuan;
create policy "pemohon perbaiki saat revisi" on public.pengajuan
  for update using (pemohon = auth.uid() and status = 'Perlu Revisi')
  with check (
    pemohon = auth.uid()
    and status = case jalur when 'pegawai' then 'Menunggu Verifikasi Kabid'
                            when 'kabid'   then 'Menunggu Verifikasi Kadis'
                            when 'kadis'   then 'Menunggu Verifikasi Sekda' end
    and coalesce(nomor,'') = '' and template_snapshot is null
    and coalesce(kabid_keputusan,'') = '' and coalesce(kadis_keputusan,'') = ''
    and coalesce(sekda_keputusan,'') = '' and coalesce(bupati_keputusan,'') = ''
    and jsonb_array_length(coalesce(dokumen_tte,'[]'::jsonb)) = 0);

-- ---------- 3) bucket dokumen: list hanya folder sendiri / staff ----------
-- Bucket tetap public, jadi getPublicUrl (/object/public/...) tetap bisa dibuka.
drop policy if exists "dokumen dibaca publik" on storage.objects;
drop policy if exists "dokumen dibaca pemilik/staff" on storage.objects;
create policy "dokumen dibaca pemilik/staff" on storage.objects
  for select using (bucket_id = 'dokumen'
    and ((storage.foldername(name))[1] = auth.uid()::text or public.is_staff()));

notify pgrst, 'reload schema';


-- >>>>>>>>>> db/keepalive.sql <<<<<<<<<<
-- Keep-alive: fungsi ringan yang dipanggil cron harian (api/keepalive.js via Vercel Cron)
-- supaya project Supabase free tidak di-pause karena 7 hari tanpa aktivitas.
-- Jalankan sekali di SQL Editor.
create or replace function public.ping()
returns timestamptz
language sql
stable
as $$ select now() $$;

grant execute on function public.ping() to anon, authenticated;

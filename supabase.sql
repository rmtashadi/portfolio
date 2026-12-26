-- Tabel komentar untuk portofolio. Jalankan SEKALI di Supabase: SQL Editor -> New query -> tempel semua -> Run.

create table if not exists public.comments (
  id         uuid primary key,
  name       text not null check (char_length(btrim(name)) between 1 and 40),
  text       text not null check (char_length(btrim(text)) between 1 and 280),
  photo      text check (photo is null or (photo like 'data:image/jpeg;base64,%' and char_length(photo) <= 30000)),
  likes      integer not null default 0 check (likes >= 0),
  owner      uuid not null,                       -- "kunci" browser pengirim; tidak bisa dibaca publik
  created_at timestamptz not null default now()
);
create index if not exists comments_created_idx on public.comments (created_at desc);

-- Keamanan: pengunjung (anon) hanya boleh MEMBACA kolom publik dan MENAMBAH komentar. Tidak bisa ubah / hapus langsung.
alter table public.comments enable row level security;
drop policy if exists "baca" on public.comments;
drop policy if exists "tambah" on public.comments;
create policy "baca"   on public.comments for select to anon using (true);
create policy "tambah" on public.comments for insert to anon with check (true);

revoke all on public.comments from anon, authenticated;
grant select (id, name, text, photo, likes, created_at) on public.comments to anon;
grant insert (id, name, text, photo, owner)             on public.comments to anon;

-- Anti banjir komentar: maks. 5 per menit per browser dan 40 per menit seluruhnya.
create or replace function public.comments_limit() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if (select count(*) from public.comments where owner = new.owner and created_at > now() - interval '1 minute') >= 5
  or (select count(*) from public.comments where created_at > now() - interval '1 minute') >= 40 then
    raise exception 'terlalu banyak komentar, coba lagi sebentar';
  end if;
  return new;
end $$;
drop trigger if exists comments_limit on public.comments;
create trigger comments_limit before insert on public.comments for each row execute function public.comments_limit();

-- Suka (+1 / -1)
create or replace function public.like_comment(cid uuid, d integer) returns void
language sql security definer set search_path = public as $$
  update public.comments set likes = greatest(0, likes + case when d > 0 then 1 else -1 end) where id = cid;
$$;

-- Hapus: hanya bila kunci browser cocok dengan pemilik komentar
create or replace function public.delete_comment(cid uuid, tok uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  delete from public.comments where id = cid and owner = tok;
  get diagnostics n = row_count;
  return n > 0;
end $$;

grant execute on function public.like_comment(uuid, integer) to anon;
grant execute on function public.delete_comment(uuid, uuid) to anon;

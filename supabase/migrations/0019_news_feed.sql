-- آخر الأخبار: admin announcements read by riders and captains, with likes and
-- comments from both roles. Admins publish from the dashboard.

create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid references public.users (id) on delete set null,
  author_name text not null default 'توصّلني',
  author_role text not null default 'admin',
  title text not null check (length(trim(title)) > 2),
  body text not null check (length(trim(body)) > 2),
  image_url text,
  pinned boolean not null default false,
  published boolean not null default true,
  created_at timestamptz not null default now()
);
create index if not exists posts_feed_idx on public.posts (published, pinned desc, created_at desc);

create table if not exists public.post_likes (
  post_id uuid not null references public.posts (id) on delete cascade,
  user_id uuid not null references public.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create table if not exists public.post_comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts (id) on delete cascade,
  author_id uuid references public.users (id) on delete set null,
  author_name text not null default 'مستخدم',
  author_role text not null default 'rider',
  body text not null check (length(trim(body)) > 0 and length(body) <= 1000),
  created_at timestamptz not null default now()
);
create index if not exists post_comments_post_idx on public.post_comments (post_id, created_at);

create or replace function public.fill_comment_author()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_name text;
  v_role text;
begin
  select name, role::text into v_name, v_role from users where id = new.author_id;
  new.author_name := coalesce(nullif(trim(v_name), ''), 'مستخدم');
  new.author_role := coalesce(v_role, 'rider');
  return new;
end $$;

drop trigger if exists post_comments_author on public.post_comments;
create trigger post_comments_author before insert on public.post_comments
for each row execute function public.fill_comment_author();

alter table public.posts enable row level security;
alter table public.post_likes enable row level security;
alter table public.post_comments enable row level security;

drop policy if exists "published posts are readable" on public.posts;
create policy "published posts are readable" on public.posts
  for select using (published or is_admin());

drop policy if exists "admins manage posts" on public.posts;
create policy "admins manage posts" on public.posts
  for all using (is_admin()) with check (is_admin());

drop policy if exists "likes are readable" on public.post_likes;
create policy "likes are readable" on public.post_likes
  for select to authenticated using (true);

drop policy if exists "users like as themselves" on public.post_likes;
create policy "users like as themselves" on public.post_likes
  for insert to authenticated with check (user_id = auth.uid());

drop policy if exists "users remove own like" on public.post_likes;
create policy "users remove own like" on public.post_likes
  for delete to authenticated using (user_id = auth.uid());

drop policy if exists "comments are readable" on public.post_comments;
create policy "comments are readable" on public.post_comments
  for select to authenticated using (true);

drop policy if exists "users write own comments" on public.post_comments;
create policy "users write own comments" on public.post_comments
  for insert to authenticated with check (author_id = auth.uid());

drop policy if exists "owner or admin deletes comment" on public.post_comments;
create policy "owner or admin deletes comment" on public.post_comments
  for delete to authenticated using (author_id = auth.uid() or is_admin());

-- One round-trip feed with counts and the current user's like state.
create or replace function public.news_feed(p_user uuid default null)
returns table (
  id uuid,
  title text,
  body text,
  author_name text,
  author_role text,
  image_url text,
  pinned boolean,
  created_at timestamptz,
  likes bigint,
  comments_count bigint,
  liked boolean
)
language sql stable security definer set search_path = public as $$
  select p.id,
         p.title,
         p.body,
         p.author_name,
         p.author_role,
         p.image_url,
         p.pinned,
         p.created_at,
         (select count(*) from post_likes l where l.post_id = p.id) as likes,
         (select count(*) from post_comments c where c.post_id = p.id) as comments_count,
         exists (
           select 1 from post_likes l
            where l.post_id = p.id and l.user_id = coalesce(p_user, auth.uid())
         ) as liked
    from posts p
   where p.published
   order by p.pinned desc, p.created_at desc
   limit 100;
$$;

create or replace function public.toggle_post_like(p_post uuid)
returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_liked boolean;
begin
  if v_uid is null then
    raise exception 'not_authenticated' using errcode = '42501';
  end if;
  if exists (select 1 from post_likes where post_id = p_post and user_id = v_uid) then
    delete from post_likes where post_id = p_post and user_id = v_uid;
    v_liked := false;
  else
    insert into post_likes (post_id, user_id) values (p_post, v_uid)
    on conflict do nothing;
    v_liked := true;
  end if;
  return v_liked;
end $$;

grant execute on function public.news_feed(uuid) to authenticated;
grant execute on function public.toggle_post_like(uuid) to authenticated;

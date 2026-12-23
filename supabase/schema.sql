-- Run this entire file in Supabase SQL Editor.
create extension if not exists pgcrypto;
create table if not exists public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 email text unique,
 full_name text not null default '',
 role text not null default 'staff' check (role in ('staff','manager','admin')),
 created_at timestamptz not null default now()
);
create table if not exists public.checklists (
 id uuid primary key default gen_random_uuid(),
 created_by uuid not null references public.profiles(id),
 title text not null default 'Night IT Checklist',
 data jsonb not null default '{}'::jsonb,
 attachments jsonb not null default '[]'::jsonb,
 status text not null default 'draft' check (status in ('draft','submitted','approved','disapproved')),
 submitted_at timestamptz,
 reviewed_by uuid references public.profiles(id),
 reviewed_at timestamptz,
 review_note text,
 created_at timestamptz not null default now()
);
create table if not exists public.app_settings (
 key text primary key,
 value text not null,
 updated_at timestamptz not null default now()
);
insert into public.app_settings(key,value) values ('retention_anchor','reviewed') on conflict (key) do nothing;
create or replace function public.current_user_role() returns text language sql stable security definer set search_path=public as $$ select role from public.profiles where id=auth.uid() $$;
create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$
begin
 insert into public.profiles(id,email,full_name,role) values(new.id,new.email,coalesce(new.raw_user_meta_data->>'full_name',''),coalesce(new.raw_user_meta_data->>'role','staff'));
 return new;
end; $$;
drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile after insert on auth.users for each row execute procedure public.handle_new_user();
alter table public.profiles enable row level security;
alter table public.checklists enable row level security;
alter table public.app_settings enable row level security;
create policy "profiles read self or managers" on public.profiles for select to authenticated using (id=auth.uid() or public.current_user_role() in ('admin','manager'));
create policy "admin update profiles" on public.profiles for update to authenticated using (public.current_user_role()='admin') with check (public.current_user_role()='admin');
create policy "checklists read own or manager" on public.checklists for select to authenticated using (created_by=auth.uid() or public.current_user_role() in ('admin','manager'));
create policy "staff create own checklist" on public.checklists for insert to authenticated with check (created_by=auth.uid());
create policy "staff update own drafts and managers review" on public.checklists for update to authenticated using ((created_by=auth.uid() and status in ('draft','disapproved')) or public.current_user_role() in ('admin','manager')) with check ((created_by=auth.uid() and status in ('draft','submitted','disapproved')) or public.current_user_role() in ('admin','manager'));
create policy "admin read settings" on public.app_settings for select to authenticated using (public.current_user_role()='admin');
create policy "admin write settings" on public.app_settings for all to authenticated using (public.current_user_role()='admin') with check (public.current_user_role()='admin');
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values ('checklist-evidence','checklist-evidence',false,20971520,array['image/jpeg','image/png','image/webp','application/pdf','application/msword','application/vnd.openxmlformats-officedocument.wordprocessingml.document']) on conflict (id) do nothing;
create policy "staff upload evidence in own folder" on storage.objects for insert to authenticated with check (bucket_id='checklist-evidence' and (storage.foldername(name))[1]=auth.uid()::text);
create policy "staff and managers read evidence" on storage.objects for select to authenticated using (bucket_id='checklist-evidence' and ((storage.foldername(name))[1]=auth.uid()::text or public.current_user_role() in ('admin','manager')));
create policy "staff delete own evidence" on storage.objects for delete to authenticated using (bucket_id='checklist-evidence' and ((storage.foldername(name))[1]=auth.uid()::text or public.current_user_role()='admin'));
-- Create the first admin manually after signing up, then run:
-- update public.profiles set role='admin' where email='YOUR_ADMIN_EMAIL';
-- Retention: pending submitted checklists are never auto-deleted. Approved/disapproved records
-- are deleted 10 days after the configured anchor; drafts after creation.
create or replace function public.cleanup_old_checklists() returns integer language plpgsql security definer set search_path=public,storage as $$
declare r record; anchor text; cutoff timestamptz; removed integer:=0; f jsonb;
begin
 select value into anchor from public.app_settings where key='retention_anchor';
 for r in select * from public.checklists loop
   if r.status='submitted' then continue; end if;
   if r.status='draft' then cutoff:=r.created_at + interval '10 days';
   elsif anchor='created' then cutoff:=r.created_at + interval '10 days';
   elsif anchor='submitted' then cutoff:=coalesce(r.submitted_at,r.created_at) + interval '10 days';
   else cutoff:=coalesce(r.reviewed_at,r.created_at) + interval '10 days'; end if;
   if now() >= cutoff then
     for f in select * from jsonb_array_elements(coalesce(r.attachments,'[]'::jsonb)) loop
       delete from storage.objects where bucket_id='checklist-evidence' and name=(f->>'path');
     end loop;
     delete from public.checklists where id=r.id; removed:=removed+1;
   end if;
 end loop;
 return removed;
end; $$;
-- Optional daily scheduler. Supabase projects with pg_cron enabled can run this:
-- create extension if not exists pg_cron;
-- select cron.schedule('cleanup-old-it-checklists','15 2 * * *', $$select public.cleanup_old_checklists();$$);

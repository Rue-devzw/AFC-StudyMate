begin;
create schema if not exists private;
revoke all on schema private from public;
create table public.regional_staff (user_id uuid primary key references auth.users(id), role text not null check (role in ('editor','administrator')));
create table public.churches (id uuid primary key default gen_random_uuid(), name text not null, location text not null, timezone text not null default 'Africa/Harare');
create table public.church_administrators (church_id uuid references public.churches(id), user_id uuid references auth.users(id), primary key(church_id,user_id));
create table public.study_profiles (id uuid primary key, owner_id uuid not null references auth.users(id), data jsonb not null default '{}', revision bigint not null default 1);
create table public.classes (id uuid primary key default gen_random_uuid(), church_id uuid not null references public.churches(id), name text not null, series text not null check(series in ('beginners','primaryPals','answer','search','discovery')), description text not null default '', meeting_day integer not null check(meeting_day between 1 and 7), meeting_time time not null default '09:00');
create table public.class_teachers (class_id uuid references public.classes(id), user_id uuid references auth.users(id), primary key(class_id,user_id));
create table public.class_memberships (class_id uuid references public.classes(id), profile_id uuid references public.study_profiles(id) on delete cascade, joined_at timestamptz not null default now(), primary key(class_id,profile_id));
create table public.curriculum_units (id text primary key, series text not null, title text not null, source_url text not null, published boolean not null default false, manifest jsonb not null default '{}');
create table public.lessons (id text primary key, unit_id text references public.curriculum_units(id), series text not null, title text not null, content jsonb not null, source_url text not null, published boolean not null default false);
create table public.sear_schedule (study_date date not null, series text not null, lesson_id text not null references public.lessons(id), primary key(study_date,series));
create table public.study_records (profile_id uuid references public.study_profiles(id) on delete cascade, kind text not null check(kind in ('completion','journal','note','memoryVerse')), record_id text not null, data jsonb not null, revision bigint not null default 1, deleted boolean not null default false, primary key(profile_id,kind,record_id));
create table public.narrations (lesson_id text primary key references public.lessons(id), storage_path text not null, language text not null default 'en' check(language='en'), published boolean not null default false);
create table public.teacher_preparation (class_id uuid references public.classes(id), lesson_id text references public.lessons(id), author_id uuid references auth.users(id), notes text not null default '', primary key(class_id,lesson_id,author_id));
create table public.audit_events (id bigint generated always as identity primary key, actor_id uuid, entity text not null, entity_id text, happened_at timestamptz not null default now());
create function private.is_regional(admin_only boolean default false) returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.regional_staff where user_id=auth.uid() and (not admin_only or role='administrator')) $$;
create function private.is_church_admin(c uuid) returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.church_administrators where church_id=c and user_id=auth.uid()) $$;
create function private.can_teach(c uuid) returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.class_teachers where class_id=c and user_id=auth.uid()) or exists(select 1 from public.classes where id=c and private.is_church_admin(church_id)) or private.is_regional(true) $$;
create function private.owns_profile(p uuid) returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from public.study_profiles where id=p and owner_id=auth.uid()) $$;
grant usage on schema private to authenticated;
grant execute on all functions in schema private to authenticated;
-- Every exposed table starts with explicit grants and database-enforced access.
do $$ declare t text; begin foreach t in array array['regional_staff','churches','church_administrators','study_profiles','classes','class_teachers','class_memberships','curriculum_units','lessons','sear_schedule','study_records','narrations','teacher_preparation','audit_events'] loop execute format('alter table public.%I enable row level security',t); execute format('revoke all on public.%I from anon, authenticated',t); end loop; end $$;
grant select on public.churches,public.classes,public.curriculum_units,public.lessons,public.sear_schedule,public.narrations to anon,authenticated;
grant select on public.regional_staff,public.church_administrators,public.class_teachers,public.study_profiles,public.class_memberships,public.study_records,public.teacher_preparation to authenticated;
grant insert,update,delete on public.churches,public.church_administrators,public.classes,public.class_teachers,public.class_memberships,public.curriculum_units,public.lessons,public.sear_schedule,public.narrations,public.teacher_preparation to authenticated;
grant insert on public.study_profiles to authenticated;
create policy regional_self on public.regional_staff for select to authenticated using(user_id=auth.uid());
create policy churches_public on public.churches for select using(true);
create policy churches_regional on public.churches for all to authenticated using(private.is_regional(true)) with check(private.is_regional(true));
create policy admins_self on public.church_administrators for select to authenticated using(user_id=auth.uid() or private.is_regional(true));
create policy admins_regional on public.church_administrators for all to authenticated using(private.is_regional(true)) with check(private.is_regional(true));
create policy profiles_owner_read on public.study_profiles for select to authenticated using(owner_id=auth.uid());
create policy profiles_owner_insert on public.study_profiles for insert to authenticated with check(owner_id=auth.uid());
create policy classes_public on public.classes for select using(true);
create policy classes_admin on public.classes for all to authenticated using(private.is_church_admin(church_id)) with check(private.is_church_admin(church_id));
create policy teachers_self on public.class_teachers for select to authenticated using(user_id=auth.uid() or private.can_teach(class_id));
create policy teachers_admin on public.class_teachers for all to authenticated using(exists(select 1 from public.classes where id=class_id and private.is_church_admin(church_id))) with check(exists(select 1 from public.classes where id=class_id and private.is_church_admin(church_id)));
create policy memberships_owner on public.class_memberships for select to authenticated using(private.owns_profile(profile_id));
create policy memberships_join on public.class_memberships for insert to authenticated with check(private.owns_profile(profile_id));
create policy memberships_leave on public.class_memberships for delete to authenticated using(private.owns_profile(profile_id));
create policy records_private on public.study_records for select to authenticated using(private.owns_profile(profile_id));
create policy preparation_staff on public.teacher_preparation for all to authenticated using(private.can_teach(class_id) and author_id=auth.uid()) with check(private.can_teach(class_id) and author_id=auth.uid());
create policy units_read on public.curriculum_units for select using(published);
create policy units_edit on public.curriculum_units for all to authenticated using(private.is_regional(true)) with check(private.is_regional(true));
create policy lessons_read on public.lessons for select using(published);
create policy lessons_edit on public.lessons for all to authenticated using(private.is_regional(true)) with check(private.is_regional(true));
create policy schedules_public on public.sear_schedule for select using(exists(select 1 from public.lessons where id=lesson_id and published));
create policy schedules_regional on public.sear_schedule for all to authenticated using(private.is_regional(true)) with check(private.is_regional(true));
create policy narrations_read on public.narrations for select using(published);
create policy narrations_regional on public.narrations for all to authenticated using(private.is_regional(true)) with check(private.is_regional(true));
-- Teachers can change public descriptions/times, never the class series or SEAR calendar.
create function public.update_class_details(class_id uuid, description text, meeting_day integer, meeting_time time) returns void language plpgsql security definer set search_path='' as $$ begin
 if not private.can_teach(class_id) then raise exception 'Not authorised' using errcode='42501'; end if;
 update public.classes c set description=update_class_details.description, meeting_day=update_class_details.meeting_day, meeting_time=update_class_details.meeting_time where c.id=class_id;
 insert into public.audit_events(actor_id,entity,entity_id) values(auth.uid(),'class_details',class_id::text);
end $$;
-- Return only a band. Memberships and named completion data are never exposed to staff.
create function public.class_study_summary(class_id uuid, study_date date) returns text language plpgsql security definer set search_path='' as $$ declare total integer; studied integer; lesson text; begin
 if not private.can_teach(class_id) then raise exception 'Not authorised' using errcode='42501'; end if;
 select s.lesson_id into lesson from public.sear_schedule s join public.classes c on c.series=s.series where c.id=class_id and s.study_date=class_study_summary.study_date;
 if lesson is null then return 'No lesson scheduled'; end if;
 select count(*) into total from public.class_memberships m where m.class_id=class_study_summary.class_id;
 if total<5 then return 'Summary unavailable for privacy'; end if;
 select count(*) into studied from public.class_memberships m where m.class_id=class_study_summary.class_id and exists(select 1 from public.study_records r where r.profile_id=m.profile_id and r.kind='completion' and r.record_id=lesson and not r.deleted);
 if studied*4<total then return 'Low'; elsif studied*2<total then return 'Some'; elsif studied*4<total*3 then return 'About half'; else return 'Most'; end if;
end $$;
-- Optimistic revisions preserve conflicts rather than silently overwriting private text.
create function public.write_study_record(profile_id uuid, kind text, record_id text, data jsonb, expected_revision bigint, deleted boolean default false) returns bigint language plpgsql security definer set search_path='' as $$ declare next_revision bigint; begin
 if not private.owns_profile(profile_id) then raise exception 'Not authorised' using errcode='42501'; end if;
 if expected_revision=0 then
 insert into public.study_records(profile_id,kind,record_id,data,deleted) values(profile_id,kind,record_id,data,deleted) on conflict do nothing returning revision into next_revision;
 else
 update public.study_records r set data=write_study_record.data,deleted=write_study_record.deleted,revision=r.revision+1 where r.profile_id=write_study_record.profile_id and r.kind=write_study_record.kind and r.record_id=write_study_record.record_id and r.revision=expected_revision returning revision into next_revision;
 end if;
 if next_revision is null then raise exception 'Study record conflict' using errcode='40001'; end if;
 return next_revision;
end $$;
create function public.update_study_profile(profile_id uuid, data jsonb, expected_revision bigint) returns bigint language plpgsql security definer set search_path='' as $$ declare r bigint; begin
 if not private.owns_profile(profile_id) then raise exception 'Not authorised' using errcode='42501'; end if;
 update public.study_profiles p set data=update_study_profile.data,revision=revision+1 where p.id=profile_id and revision=expected_revision returning revision into r;
 if r is null then raise exception 'Profile conflict' using errcode='40001'; end if; return r;
end $$;
revoke all on function public.update_class_details(uuid,text,integer,time),public.class_study_summary(uuid,date),public.write_study_record(uuid,text,text,jsonb,bigint,boolean),public.update_study_profile(uuid,jsonb,bigint) from public,anon;
grant execute on function public.update_class_details(uuid,text,integer,time),public.class_study_summary(uuid,date),public.write_study_record(uuid,text,text,jsonb,bigint,boolean),public.update_study_profile(uuid,jsonb,bigint) to authenticated;
insert into storage.buckets(id,name,public) values('study-audio','study-audio',true),('curriculum','curriculum',true) on conflict(id) do nothing;
create policy published_files on storage.objects for select using(bucket_id in ('study-audio','curriculum'));
create policy regional_upload on storage.objects for insert to authenticated with check(bucket_id in ('study-audio','curriculum') and private.is_regional(true));
create policy regional_replace on storage.objects for update to authenticated using(bucket_id in ('study-audio','curriculum') and private.is_regional(true)) with check(bucket_id in ('study-audio','curriculum') and private.is_regional(true));
create policy regional_remove on storage.objects for delete to authenticated using(bucket_id in ('study-audio','curriculum') and private.is_regional(true));
-- A region can never assign a lesson to the wrong series or an inconsistent week.
alter table public.curriculum_units add constraint unit_series_unique unique(id,series);
alter table public.lessons add constraint lesson_series_unique unique(id,series);
alter table public.lessons add constraint lesson_unit_series foreign key(unit_id,series) references public.curriculum_units(id,series);
alter table public.sear_schedule add constraint schedule_lesson_series foreign key(lesson_id,series) references public.lessons(id,series);
alter table public.sear_schedule add constraint schedule_week_key check(series='daybreak' or extract(isodow from study_date)=1);
alter table public.classes add constraint study_meeting_day check(meeting_day=case when series='discovery' then 3 else 7 end);
alter table public.curriculum_units add constraint valid_series check(series in ('beginners','primaryPals','answer','search','discovery','daybreak'));
commit;

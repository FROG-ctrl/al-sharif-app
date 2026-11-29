-- ============================================================
-- إعداد جدول التجارب/التقييمات (reviews) + التخزين
-- شغّل الملف ده مرة واحدة من Supabase → SQL Editor.
-- آمن إنك تشغّله أكتر من مرة.
-- ============================================================

-- 1) الأعمدة المطلوبة -------------------------------------------------
alter table public.reviews
  add column if not exists media_url  text,
  add column if not exists media_type text,
  add column if not exists is_published boolean not null default false;

-- 2) تفعيل RLS --------------------------------------------------------
alter table public.reviews enable row level security;

-- 3) القراءة للجميع (المنشور فقط) -------------------------------------
drop policy if exists "reviews are readable by everyone" on public.reviews;
create policy "reviews are readable by everyone"
  on public.reviews for select
  using (is_published = true);

-- 4) المستخدم يقدر يبعت تجربة كمسودة فقط -------------------------------
--    (مش يقدر ينشرها بنفسه، ولا يعدّل أو يمسح)
drop policy if exists "anyone can submit a pending review" on public.reviews;
create policy "anyone can submit a pending review"
  on public.reviews for insert
  to anon, authenticated
  with check (
    is_published = false
    and length(trim(name)) between 1 and 80
    and length(trim(comment)) between 1 and 2000
    and (rating is null or rating between 1 and 5)
  );

-- 5) صلاحيات المالك (الداش بورد) --------------------------------------
--    بتعتمد على public.is_admin() الموجودة عندك بالفعل.
drop policy if exists "admin reads all reviews" on public.reviews;
create policy "admin reads all reviews"
  on public.reviews for select
  to authenticated
  using (public.is_admin());

drop policy if exists "admin inserts reviews" on public.reviews;
create policy "admin inserts reviews"
  on public.reviews for insert
  to authenticated
  with check (public.is_admin());

drop policy if exists "admin updates reviews" on public.reviews;
create policy "admin updates reviews"
  on public.reviews for update
  to authenticated
  using (public.is_admin())
  with check (public.is_admin());

drop policy if exists "admin deletes reviews" on public.reviews;
create policy "admin deletes reviews"
  on public.reviews for delete
  to authenticated
  using (public.is_admin());

-- 6) التخزين: bucket اسمه reviews -------------------------------------
insert into storage.buckets (id, name, public)
values ('reviews', 'reviews', true)
on conflict (id) do update set public = true;

-- القراءة العامة للملفات (الصور/الفيديوهات) بتشتغل للـ bucket العام،
-- لكن بنضيف سياسة قراءة صريحة كمان.
drop policy if exists "review media is public" on storage.objects;
create policy "review media is public"
  on storage.objects for select
  to anon, authenticated
  using (bucket_id = 'reviews');

-- أي مستخدم (أو زائر) يقدر يرفع ملف تجربته
drop policy if exists "review media upload" on storage.objects;
create policy "review media upload"
  on storage.objects for insert
  to anon, authenticated
  with check (bucket_id = 'reviews');

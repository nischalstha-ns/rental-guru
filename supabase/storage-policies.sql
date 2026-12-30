-- =====================================================
-- STORAGE BUCKETS & POLICIES (fresh setup step 3 of 3)
-- Apply after rls-policies.sql: admin/role checks use the
-- public.is_admin() / public.current_user_role() /
-- public.can_view_profile() helpers defined there. Storage policies
-- live on storage.objects but may call public-schema helpers.
-- Original file checked auth.jwt() ->> 'role', which is the Postgres
-- role ('authenticated'), so landlord/admin storage checks never matched.
--
-- Path convention (enforced): every object lives under a folder named
-- by its owner's auth uid:  <uid>/<file>.  Property images are in a
-- public bucket for listings, so reads are public; writes are limited
-- to the owner's own folder and to landlord/manager/admin app roles.
-- Note: because property-images is public, an unapproved property's
-- image is readable by anyone who knows its URL; keep unapproved
-- uploads out of this bucket or switch it private + signed URLs.
-- =====================================================

INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types) VALUES
  ('user-documents', 'user-documents', false, 10485760,
   ARRAY['application/pdf', 'image/jpeg', 'image/png']),
  ('property-images', 'property-images', true, 5242880,
   ARRAY['image/jpeg', 'image/png', 'image/webp']),
  ('user-avatars', 'user-avatars', false, 2097152,
   ARRAY['image/jpeg', 'image/png', 'image/webp'])
ON CONFLICT (id) DO UPDATE
  SET public = EXCLUDED.public,
      file_size_limit = EXCLUDED.file_size_limit,
      allowed_mime_types = EXCLUDED.allowed_mime_types;

-- USER DOCUMENTS: own folder only; admin may read all.
DROP POLICY IF EXISTS "Allow authenticated users to upload own documents" ON storage.objects;
DROP POLICY IF EXISTS "Allow users to read their own documents" ON storage.objects;
DROP POLICY IF EXISTS "Allow users to update their own documents" ON storage.objects;
DROP POLICY IF EXISTS "Allow users to delete their own documents" ON storage.objects;
DROP POLICY IF EXISTS "Allow admins to read all documents" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_documents_insert_own" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_documents_select_own_or_admin" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_documents_update_own" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_documents_delete_own" ON storage.objects;
CREATE POLICY "storage_user_documents_insert_own" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'user-documents' AND (storage.foldername(name))[1] = auth.uid()::text);
CREATE POLICY "storage_user_documents_select_own_or_admin" ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'user-documents'
         AND ((storage.foldername(name))[1] = auth.uid()::text OR public.is_admin()));
CREATE POLICY "storage_user_documents_update_own" ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'user-documents' AND (storage.foldername(name))[1] = auth.uid()::text)
  WITH CHECK (bucket_id = 'user-documents' AND (storage.foldername(name))[1] = auth.uid()::text);
CREATE POLICY "storage_user_documents_delete_own" ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'user-documents' AND (storage.foldername(name))[1] = auth.uid()::text);

-- PROPERTY IMAGES: public read; write only in own folder, only for
-- landlord/property_manager app roles (admin may manage any folder).
DROP POLICY IF EXISTS "Anyone can view property images" ON storage.objects;
DROP POLICY IF EXISTS "Landlords can upload their property images" ON storage.objects;
DROP POLICY IF EXISTS "Landlords can update their property images" ON storage.objects;
DROP POLICY IF EXISTS "Landlords can delete their property images" ON storage.objects;
DROP POLICY IF EXISTS "storage_property_images_select_public" ON storage.objects;
DROP POLICY IF EXISTS "storage_property_images_insert_owner" ON storage.objects;
DROP POLICY IF EXISTS "storage_property_images_update_owner" ON storage.objects;
DROP POLICY IF EXISTS "storage_property_images_delete_owner" ON storage.objects;
CREATE POLICY "storage_property_images_select_public" ON storage.objects FOR SELECT TO public
  USING (bucket_id = 'property-images');
CREATE POLICY "storage_property_images_insert_owner" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'property-images'
              AND ((storage.foldername(name))[1] = auth.uid()::text
                   AND public.current_user_role() IN ('landlord', 'property_manager')
                   OR public.is_admin()));
CREATE POLICY "storage_property_images_update_owner" ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'property-images'
         AND ((storage.foldername(name))[1] = auth.uid()::text
              AND public.current_user_role() IN ('landlord', 'property_manager')
              OR public.is_admin()))
  WITH CHECK (bucket_id = 'property-images'
              AND ((storage.foldername(name))[1] = auth.uid()::text
                   AND public.current_user_role() IN ('landlord', 'property_manager')
                   OR public.is_admin()));
CREATE POLICY "storage_property_images_delete_owner" ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'property-images'
         AND ((storage.foldername(name))[1] = auth.uid()::text
              AND public.current_user_role() IN ('landlord', 'property_manager')
              OR public.is_admin()));

-- USER AVATARS: own folder write; read own, admin, or a related party's
-- avatar (same relation rules as profile visibility). The folder name
-- is cast to UUID only after a format check so malformed paths cannot
-- raise cast errors.
DROP POLICY IF EXISTS "Allow users to upload avatars" ON storage.objects;
DROP POLICY IF EXISTS "Allow users to read their own avatar" ON storage.objects;
DROP POLICY IF EXISTS "Allow users to update their own avatar" ON storage.objects;
DROP POLICY IF EXISTS "Allow users to delete their own avatar" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_avatars_insert_own" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_avatars_select_related" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_avatars_update_own" ON storage.objects;
DROP POLICY IF EXISTS "storage_user_avatars_delete_own" ON storage.objects;
CREATE POLICY "storage_user_avatars_insert_own" ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'user-avatars' AND (storage.foldername(name))[1] = auth.uid()::text);
CREATE POLICY "storage_user_avatars_select_related" ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'user-avatars'
         AND ((storage.foldername(name))[1] = auth.uid()::text
              OR ((storage.foldername(name))[1] ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
                  AND public.can_view_profile((storage.foldername(name))[1]::uuid))));
CREATE POLICY "storage_user_avatars_update_own" ON storage.objects FOR UPDATE TO authenticated
  USING (bucket_id = 'user-avatars' AND (storage.foldername(name))[1] = auth.uid()::text)
  WITH CHECK (bucket_id = 'user-avatars' AND (storage.foldername(name))[1] = auth.uid()::text);
CREATE POLICY "storage_user_avatars_delete_own" ON storage.objects FOR DELETE TO authenticated
  USING (bucket_id = 'user-avatars' AND (storage.foldername(name))[1] = auth.uid()::text);

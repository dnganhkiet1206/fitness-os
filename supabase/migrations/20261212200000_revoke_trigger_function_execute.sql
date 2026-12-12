-- Close the Supabase security-advisor warnings "Public can execute SECURITY DEFINER function"
-- (lint 0028) and "Function search path mutable" (lint 0011), found after the 12/12/2026 deploy.
--
-- The flagged SECURITY DEFINER functions are trigger / event-trigger functions: Postgres runs them
-- from their triggers and never needs the caller's EXECUTE privilege at fire time, and calling one
-- directly through /rest/v1/rpc only errors. Revoking EXECUTE from PUBLIC, anon and authenticated
-- therefore changes no behaviour; it removes them from the public API surface. `rls_auto_enable`
-- (Supabase's "auto-enable RLS on new tables" event trigger) was created outside this repository,
-- so every statement is guarded and the file also applies to databases that lack a function.
--
-- Đóng 2 cảnh báo bảo mật Supabase sau deploy 12/12 (Kiệt: "sửa luôn 2 cảnh báo bảo mật"): các
-- hàm trigger chạy quyền cao không cần quyền EXECUTE của người gọi, nên thu hồi khỏi PUBLIC /
-- anon / authenticated không đổi hành vi nào. Kèm ghim search_path cho `community_fold`.
DO $$
DECLARE
  fn text;
BEGIN
  FOREACH fn IN ARRAY ARRAY[
    'public.rls_auto_enable()',
    'public.handle_new_user()',
    'public.trim_coach_memory()',
    'public.community_count_bump()',
    'public.community_blocks_unfollow()',
    'public.community_reports_autohide()'
  ] LOOP
    IF to_regprocedure(fn) IS NOT NULL THEN
      EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon, authenticated', fn);
    END IF;
  END LOOP;

  IF to_regprocedure('public.community_fold(text)') IS NOT NULL THEN
    ALTER FUNCTION public.community_fold(text) SET search_path = public, pg_temp;
  END IF;
END
$$;

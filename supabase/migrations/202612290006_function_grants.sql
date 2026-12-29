-- Tidy execute rights: helpers that visitors, or anyone, have no reason to call directly.
revoke execute on function public.dcp_member(uuid, text[]) from public, anon;
grant execute on function public.dcp_member(uuid, text[]) to authenticated;
revoke execute on function public.dcp_touch() from public, anon, authenticated;
do $$ begin
  -- role_perms only exists where the base schema was used
  if to_regprocedure('public.role_perms(text)') is not null then
    revoke execute on function public.role_perms(text) from public, anon, authenticated;
  end if;
end $$;

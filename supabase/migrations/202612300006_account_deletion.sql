-- Self-service account deletion. Additive; needs everything before it.
-- Removes the person's sign-in and personal details. Records a clinic made stay with the clinic.
begin;

create function public.delete_my_account() returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); old text;
begin
  if me is null or not public.mfa_ok() then raise exception 'You do not have permission to change this.'; end if;
  -- a clinic must never be left without an owner
  if exists (select 1 from public.organization_members m where m.user_id = me and m.role = 'org_owner' and m.status = 'active'
      and not exists (select 1 from public.organization_members x where x.org_id = m.org_id and x.user_id <> me and x.role = 'org_owner' and x.status = 'active')) then
    raise exception 'You are the only owner of a clinic. Contact us to close the clinic first.'; end if;
  select email into old from auth.users where id = me;
  update public.organization_members set status = 'suspended' where user_id = me;
  update public.portal_links set active = false where user_id = me;
  update public.portal_invites set email = 'deleted' where email = lower(old);
  update public.invitations set email = 'deleted' where lower(email) = lower(old);
  update public.profiles set full_name = null, phone = null, email = null where id = me;
  delete from public.platform_admins where user_id = me;
  delete from auth.mfa_factors where user_id = me;
  delete from auth.sessions where user_id = me;
  delete from auth.identities where user_id = me;
  update auth.users set email = 'deleted-' || me || '@deleted.invalid', encrypted_password = '', phone = null,
    raw_user_meta_data = '{}', banned_until = 'infinity' where id = me;
end $$;

revoke execute on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
commit;

ALTER TABLE public.profiles ALTER COLUMN member_code DROP DEFAULT;

CREATE OR REPLACE FUNCTION public.chogame_assign_member_code()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  v_existing_code text;
BEGIN
  SELECT p.member_code INTO v_existing_code
  FROM public.profiles p
  WHERE p.id=NEW.id;

  IF v_existing_code IS NOT NULL THEN
    NEW.member_code:=v_existing_code;
  ELSE
    NEW.member_code:='CG-TV-'||lpad(nextval('public.chogame_member_code_seq')::text,6,'0');
  END IF;

  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS chogame_profiles_assign_member_code ON public.profiles;
CREATE TRIGGER chogame_profiles_assign_member_code
BEFORE INSERT ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.chogame_assign_member_code();

REVOKE EXECUTE ON FUNCTION public.chogame_assign_member_code() FROM PUBLIC,anon,authenticated;

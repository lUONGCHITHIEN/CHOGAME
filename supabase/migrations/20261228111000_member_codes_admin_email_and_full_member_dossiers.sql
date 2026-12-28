-- Stable, immutable member code for every CHOGAME account.
CREATE SEQUENCE IF NOT EXISTS public.chogame_member_code_seq START WITH 1 INCREMENT BY 1 NO CYCLE;

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS member_code text;

UPDATE public.profiles
SET member_code='CG-TV-'||lpad(nextval('public.chogame_member_code_seq')::text,6,'0')
WHERE member_code IS NULL OR btrim(member_code)='';

ALTER TABLE public.profiles
  ALTER COLUMN member_code SET DEFAULT ('CG-TV-'||lpad(nextval('public.chogame_member_code_seq')::text,6,'0')),
  ALTER COLUMN member_code SET NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS profiles_member_code_uidx ON public.profiles(member_code);

CREATE OR REPLACE FUNCTION public.chogame_keep_member_code_immutable()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'public','pg_temp'
AS $function$
BEGIN
  IF NEW.member_code IS DISTINCT FROM OLD.member_code THEN
    RAISE EXCEPTION 'Mã thành viên là mã cố định, không được chỉnh sửa.';
  END IF;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS chogame_profiles_member_code_immutable ON public.profiles;
CREATE TRIGGER chogame_profiles_member_code_immutable
BEFORE UPDATE OF member_code ON public.profiles
FOR EACH ROW EXECUTE FUNCTION public.chogame_keep_member_code_immutable();

-- Login email is only returned by an Admin-guarded RPC, never via profiles.
DROP FUNCTION IF EXISTS public.chogame_admin_list_members();
CREATE FUNCTION public.chogame_admin_list_members()
RETURNS TABLE(
  user_id uuid,
  member_code text,
  email text,
  email_confirmed_at timestamptz,
  full_name text,
  phone text,
  zalo_phone text,
  bank_name text,
  bank_account text,
  bank_holder text,
  role text,
  created_at timestamptz,
  auth_created_at timestamptz,
  last_sign_in_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;

  RETURN QUERY
  SELECT p.id,p.member_code,u.email::text,u.email_confirmed_at,
         p.full_name,p.phone,p.zalo_phone,p.bank_name,p.bank_account,
         p.bank_holder,p.role,p.created_at,u.created_at,u.last_sign_in_at
  FROM public.profiles p
  LEFT JOIN auth.users u ON u.id=p.id
  ORDER BY p.created_at DESC,p.member_code ASC;
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_admin_list_members() FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_list_members() TO authenticated;

-- Additional Admin-only dossier data: listings, auctions, order chat and moderation.
CREATE OR REPLACE FUNCTION public.chogame_admin_get_member_dossier_extra(p_member_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public','pg_temp'
AS $function$
DECLARE
  v_result jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.chogame_is_admin() THEN
    RAISE EXCEPTION 'Không có quyền quản trị.';
  END IF;

  IF p_member_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p WHERE p.id=p_member_id AND p.role<>'admin'
  ) THEN
    RAISE EXCEPTION 'Không tìm thấy hồ sơ thành viên.';
  END IF;

  SELECT jsonb_build_object(
    'products',COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id',p.id,'product_code',p.product_code,'game_name',p.game_name,
        'description',p.description,'price',p.price,'listing_type',p.listing_type,
        'status',p.status,'rejection_reason',p.rejection_reason,
        'deleted_at',p.deleted_at,'deletion_reason',p.deletion_reason,
        'created_at',p.created_at,'image_count',cardinality(p.image_urls)
      ) ORDER BY p.created_at DESC,p.id DESC)
      FROM public.products p WHERE p.seller_id=p_member_id
    ),'[]'::jsonb),

    'auctions',COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'auction_id',a.id,'product_id',p.id,'product_code',p.product_code,
        'game_name',p.game_name,'member_role',
          CASE WHEN p.seller_id=p_member_id THEN 'seller' ELSE 'bidder' END,
        'status',a.status,'starting_price',a.starting_price,
        'current_price',a.current_price,'min_increment',a.min_increment,
        'bid_count',a.bid_count,'started_at',a.started_at,
        'ends_at',a.ends_at,'ended_at',a.ended_at,'created_at',a.created_at,
        'order_id',a.order_id,
        'member_bids',COALESCE((
          SELECT jsonb_agg(jsonb_build_object(
            'id',b.id,'bid_no',b.bid_no,'amount',b.amount,'created_at',b.created_at
          ) ORDER BY b.created_at DESC,b.bid_no DESC)
          FROM public.chogame_auction_bids b
          WHERE b.auction_id=a.id AND b.bidder_id=p_member_id
        ),'[]'::jsonb)
      ) ORDER BY a.created_at DESC,a.id DESC)
      FROM public.chogame_auctions a
      JOIN public.products p ON p.id=a.product_id
      WHERE p.seller_id=p_member_id
         OR EXISTS(
           SELECT 1 FROM public.chogame_auction_bids b
           WHERE b.auction_id=a.id AND b.bidder_id=p_member_id
         )
    ),'[]'::jsonb),

    'order_messages',COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id',m.id,'order_id',m.order_id,'order_code',o.order_code,
        'sender_id',m.sender_id,'sender_name',sp.full_name,
        'sender_role',CASE WHEN m.sender_id=p_member_id THEN 'member' ELSE 'counterparty' END,
        'body',m.body,'created_at',m.created_at
      ) ORDER BY m.created_at ASC,m.id ASC)
      FROM public.chogame_order_messages m
      JOIN public.orders o ON o.id=m.order_id
      LEFT JOIN public.profiles sp ON sp.id=m.sender_id
      WHERE o.buyer_id=p_member_id OR o.seller_id=p_member_id
    ),'[]'::jsonb),

    'blocked_order_messages',COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id',b.id,'order_id',b.order_id,'order_code',o.order_code,
        'sender_id',b.sender_id,'attempted_body',b.attempted_body,
        'block_reason',b.block_reason,'created_at',b.created_at
      ) ORDER BY b.created_at DESC,b.id DESC)
      FROM public.chogame_order_message_blocks b
      JOIN public.orders o ON o.id=b.order_id
      WHERE (o.buyer_id=p_member_id OR o.seller_id=p_member_id)
        AND b.sender_id=p_member_id
    ),'[]'::jsonb),

    'moderation_cases',COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id',c.id,'order_id',c.order_id,'order_code',o.order_code,
        'case_type',c.case_type,'status',c.status,
        'resolution_note',c.resolution_note,'defaulting_party',c.defaulting_party,
        'penalty_percent',c.penalty_percent,'penalty_amount',c.penalty_amount,
        'refund_amount',c.refund_amount,'opened_at',c.opened_at,
        'warned_at',c.warned_at,'resolved_at',c.resolved_at,
        'terminated_at',c.terminated_at,'updated_at',c.updated_at,
        'member_role',CASE WHEN o.buyer_id=p_member_id THEN 'buyer' ELSE 'seller' END
      ) ORDER BY c.opened_at DESC,c.id DESC)
      FROM public.chogame_order_moderation_cases c
      JOIN public.orders o ON o.id=c.order_id
      WHERE o.buyer_id=p_member_id OR o.seller_id=p_member_id
    ),'[]'::jsonb),

    'moderation_events',COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id',ev.id,'order_id',ev.order_id,'order_code',o.order_code,
        'actor_id',ev.actor_id,'actor_name',actor.full_name,
        'event_type',ev.event_type,'note',ev.note,
        'metadata',ev.metadata,'created_at',ev.created_at
      ) ORDER BY ev.created_at DESC,ev.id DESC)
      FROM public.chogame_order_moderation_events ev
      JOIN public.orders o ON o.id=ev.order_id
      LEFT JOIN public.profiles actor ON actor.id=ev.actor_id
      WHERE o.buyer_id=p_member_id OR o.seller_id=p_member_id
    ),'[]'::jsonb),

    'penalties',COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'id',p.id,'order_id',p.order_id,'penalty_type',p.penalty_type,
        'penalty_percent',p.penalty_percent,'base_amount',p.base_amount,
        'penalty_amount',p.penalty_amount,'collected_amount',p.collected_amount,
        'outstanding_amount',p.outstanding_amount,'status',p.status,
        'reason',p.reason,'created_at',p.created_at,'updated_at',p.updated_at
      ) ORDER BY p.created_at DESC,p.id DESC)
      FROM public.chogame_account_penalties p WHERE p.user_id=p_member_id
    ),'[]'::jsonb)
  ) INTO v_result;

  RETURN COALESCE(v_result,'{}'::jsonb);
END;
$function$;

REVOKE ALL ON FUNCTION public.chogame_admin_get_member_dossier_extra(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.chogame_admin_get_member_dossier_extra(uuid) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.chogame_keep_member_code_immutable() FROM PUBLIC,anon,authenticated;

-- ============================================================
-- お楽しみ鮮魚便：まささん用画面を「常に最新」にするための仕組み
-- Supabase ダッシュボード → SQL Editor に全文を貼って、1回だけ実行してください。
-- 何度実行しても大丈夫な形にしてあります（秘密情報は含まれません）。
--
-- やっていること：
--  ・まささん用の画面（masa-orders.html）が、合言葉（リンクの ?k= の値）を
--    渡すと、その時いちばん新しい注文だけを返す関数を作ります。
--  ・合言葉が違うと何も返しません。
--  ・返すのは発送作業に必要な範囲だけです
--    （名前・連絡先・注文内容・金額・支払い方法・状態・発送済みかどうか）。
--  ・お客さんの住所やメモなどは返しません。
-- ============================================================

create or replace function public.sengyo_masa_orders(p_key text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_key text;
  v_campaigns jsonb;
  v_result jsonb;
begin
  -- 合言葉は、管理画面が作る写し（sengyo_settings の id=2）の中にある
  select payload ->> 'viewKey' into v_key
  from public.sengyo_settings where id = 2;

  if v_key is null or v_key = '' or p_key is null or p_key <> v_key then
    return null;
  end if;

  -- 営業（その月の「今月の内容」の名前）の対応表
  select coalesce(payload -> 'campaigns', '{}'::jsonb) into v_campaigns
  from public.sengyo_settings where id = 1;
  v_campaigns := coalesce(v_campaigns, '{}'::jsonb);

  with marks as (
    -- 「発送済みの印」の行（注文番号の末尾が -SHIP / -UNSHIP）を取り出す。
    -- 同じ注文に複数あれば、いちばん新しい印が正。
    select distinct on (regexp_replace(order_no, '-(SHIP|UNSHIP)$', ''))
      regexp_replace(order_no, '-(SHIP|UNSHIP)$', '') as base_no,
      (order_no like '%-SHIP') as shipped
    from public.sengyo_orders
    where order_no like '%-SHIP' or order_no like '%-UNSHIP'
    order by regexp_replace(order_no, '-(SHIP|UNSHIP)$', ''), ordered_at desc
  ),
  real_orders as (
    select *
    from public.sengyo_orders
    where order_no not like '%-SHIP' and order_no not like '%-UNSHIP'
    order by ordered_at desc
    limit 500
  )
  select coalesce(jsonb_agg(row_obj order by ord desc), '[]'::jsonb)
  into v_result
  from (
    select
      o.ordered_at as ord,
      jsonb_build_object(
        'no', o.order_no,
        'member_id', coalesce(o.member_id::text, ''),
        'name', coalesce(nullif(o.member_name, ''), '名前なし'),
        'contact', coalesce(nullif(m.phone, ''), nullif(m.facebook, ''), ''),
        'date', to_char(o.ordered_at at time zone 'Asia/Tokyo', 'YYYY-MM-DD'),
        'dt', to_char(o.ordered_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
        'month', to_char(o.ordered_at at time zone 'Asia/Tokyo', 'YYYY-MM'),
        'campaign', coalesce(
          nullif((regexp_match(o.detail, '営業：([^／]*)'))[1], ''),
          (extract(year from (o.ordered_at at time zone 'Asia/Tokyo'))::int)::text || '年'
            || (extract(month from (o.ordered_at at time zone 'Asia/Tokyo'))::int)::text || '月'
            || case
                 when coalesce(v_campaigns ->> to_char(o.ordered_at at time zone 'Asia/Tokyo', 'YYYY-MM'), '') <> ''
                 then '：' || (v_campaigns ->> to_char(o.ordered_at at time zone 'Asia/Tokyo', 'YYYY-MM'))
                 else ''
               end
        ),
        'detail', coalesce(o.detail, ''),
        'total', coalesce(o.total_usd, 0),
        'pay', coalesce((regexp_match(o.detail, '支払い：([^／]*)'))[1], ''),
        'status', case
          when coalesce((regexp_match(o.detail, '状態：([^／]*)'))[1], '') = 'お届け済み' then 'お届け済み'
          when coalesce(mk.shipped, false)
            or o.status = 'shipped'
            or o.shipped_at is not null
            or coalesce((regexp_match(o.detail, '状態：([^／]*)'))[1], '') = '発送済み'
            then '発送済み'
          else coalesce(nullif((regexp_match(o.detail, '状態：([^／]*)'))[1], ''), '注文を受けた')
        end,
        'shipped', (
          coalesce(mk.shipped, false)
          or o.status = 'shipped'
          or o.shipped_at is not null
          or coalesce((regexp_match(o.detail, '状態：([^／]*)'))[1], '') in ('発送済み', 'お届け済み')
        )
      ) as row_obj
    from real_orders o
    left join public.sengyo_members m on m.id = o.member_id
    left join marks mk on mk.base_no = o.order_no
  ) s;

  return coalesce(v_result, '[]'::jsonb);
end;
$$;

-- 匿名（リンクを開いたまささん）からも呼べるようにする
grant execute on function public.sengyo_masa_orders(text) to anon, authenticated;

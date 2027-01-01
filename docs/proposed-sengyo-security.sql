-- 提案のみ。未適用。鮮魚便（sengyo_*）のテーブルだけを対象にします。
-- 適用前に、別環境または管理者の確認で内容を検証してください。
-- service_role の権限は変更しません。
begin;

revoke all privileges on table
  public.sengyo_members,
  public.sengyo_orders,
  public.sengyo_skips,
  public.sengyo_settings,
  public.sengyo_admins
from public, anon, authenticated;

grant insert on public.sengyo_members, public.sengyo_orders, public.sengyo_skips to anon;
grant select on public.sengyo_settings to anon;

grant select, insert, update, delete on
  public.sengyo_members,
  public.sengyo_orders,
  public.sengyo_skips,
  public.sengyo_settings
to authenticated;

alter table public.sengyo_members add constraint sengyo_members_input_check check (
  length(btrim(name)) between 1 and 200
  and length(address) <= 1000
  and length(phone) <= 100
  and length(facebook) <= 200
  and length(note) <= 2000
  and length(memo) <= 5000
) not valid;

alter table public.sengyo_orders add constraint sengyo_orders_input_check check (
  total_usd >= 150
  and sets between 0 and 10
  and jsonb_typeof(addons) = 'array'
  and length(order_no) between 1 and 100
  and length(member_name) <= 200
  and length(detail) <= 20000
  and length(note) <= 2000
) not valid;

-- 匿名ユーザーが送信した注文でも、アプリの金額計算をそのまま信用することはできません。
-- 商品価格・締切・1会員1か月1回の完全な検証には、別途サーバー側の注文処理が必要です。
-- スパム対策として、サーバー側の回数制限も別途必要です。

commit;

-- 適用後に、鮮魚便テーブルの権限と既存データの違反がないことを確認してください。
-- 問題がなければ次を別途実行します。
-- alter table public.sengyo_members validate constraint sengyo_members_input_check;
-- alter table public.sengyo_orders validate constraint sengyo_orders_input_check;

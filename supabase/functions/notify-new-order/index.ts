// お楽しみ鮮魚便：新しい注文が入ったら、メールで知らせる仕組み
// Supabase の Database Webhook（sengyo_orders への INSERT）から呼ばれます。
//
// 宛先は、お店の設定（sengyo_settings の id=1 の payload.notify）から読みます。
//   notify.owner … 兄貴のメールアドレス（無ければ tmmygu40@gmail.com）
//   notify.masa  … まささんのメールアドレス（空なら送りません。後から管理画面で入れられます）
//
// 必要な秘密情報（Edge Function の Secrets に登録）：
//   RESEND_API_KEY … メール送信用サービス「Resend」のAPIキー
//   （SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY は自動で入っています）
//
// 送信元は Resend の初期ドメイン（onboarding@resend.dev）を使います。
// この送信元から送れるのは、Resend に登録した本人のアドレス宛だけです。
// まささんなど他の人へも送るには、Resend で独自ドメインの認証が要ります
// （手順は docs/まささん画面と通知_セットアップ手順.md を見てください）。

// deno-lint-ignore-file no-explicit-any
declare const Deno: any;

const FALLBACK_OWNER = "tmmygu40@gmail.com";

function isMarker(orderNo: string): boolean {
  // 「発送済みの印」の行は注文ではないので知らせない
  return /-(SHIP|UNSHIP)$/.test(orderNo || "");
}

function yen(n: number): string {
  return "$" + (Number(n) || 0);
}

Deno.serve(async (req: Request) => {
  try {
    const payload = await req.json().catch(() => null);
    const record = payload?.record ?? payload;
    if (!record || typeof record !== "object") {
      return new Response("no record", { status: 200 });
    }
    const orderNo = String(record.order_no ?? "");
    if (!orderNo || isMarker(orderNo)) {
      return new Response("skipped", { status: 200 });
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const resendKey = Deno.env.get("RESEND_API_KEY") ?? "";
    if (!supabaseUrl || !serviceKey) {
      return new Response("missing supabase env", { status: 500 });
    }

    // 宛先を設定から読む（後から管理画面で変更できる）
    let owner = FALLBACK_OWNER;
    let masa = "";
    try {
      const res = await fetch(
        `${supabaseUrl}/rest/v1/sengyo_settings?id=eq.1&select=payload`,
        {
          headers: {
            apikey: serviceKey,
            Authorization: `Bearer ${serviceKey}`,
          },
        },
      );
      if (res.ok) {
        const rows = await res.json();
        const notify = rows?.[0]?.payload?.notify ?? {};
        if (typeof notify.owner === "string" && notify.owner.includes("@")) {
          owner = notify.owner.trim();
        }
        if (typeof notify.masa === "string" && notify.masa.includes("@")) {
          masa = notify.masa.trim();
        }
      }
    } catch (_e) {
      // 設定が読めなくても、兄貴宛には送る
    }

    const to = [owner, masa].filter((v, i, a) => v && a.indexOf(v) === i);
    if (!to.length) return new Response("no recipients", { status: 200 });
    if (!resendKey) {
      return new Response("missing RESEND_API_KEY", { status: 500 });
    }

    const name = String(record.member_name ?? "");
    const detail = String(record.detail ?? "");
    const total = Number(record.total_usd ?? 0);
    const subject = `【お楽しみ鮮魚便】新しい注文が入りました（${name}さん／${yen(total)}）`;
    const text = [
      "新しい注文が入りました。",
      "",
      `お客さん：${name}さん`,
      `注文番号：${orderNo}`,
      `合計：${yen(total)}`,
      detail ? `内容：${detail}` : "",
      "",
      "注文の確認は管理画面から、発送の担当はまささん用の画面からお願いします。",
    ].filter((l) => l !== "").join("\n");

    const sendRes = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${resendKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        from: "お楽しみ鮮魚便 <onboarding@resend.dev>",
        to,
        subject,
        text,
      }),
    });
    if (!sendRes.ok) {
      const body = await sendRes.text().catch(() => "");
      return new Response(`resend failed: ${sendRes.status} ${body}`, {
        status: 502,
      });
    }
    return new Response("sent", { status: 200 });
  } catch (e) {
    return new Response(`error: ${e}`, { status: 500 });
  }
});

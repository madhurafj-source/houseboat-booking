// guest-api: the server side of online booking and Razorpay payment.
// It runs on Supabase's servers because it needs secret keys that must never be put in the website.
//
//   action "start"   : hold the boat, create a Razorpay order, return what the checkout window needs
//   action "confirm" : the guest finished paying; check Razorpay's signature, then confirm the booking
//   Razorpay webhook : the same confirmation, sent by Razorpay itself in case the guest closed the page
//
// Secrets to add in Supabase (Edge Functions > Secrets): RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET, RAZORPAY_WEBHOOK_SECRET
import { createClient } from "npm:@supabase/supabase-js@2";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

function secretKey(): string {
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;
  const raw = Deno.env.get("SUPABASE_SECRET_KEYS") ?? "";
  try {
    const m = JSON.parse(raw);
    return m.default ?? (Object.values(m)[0] as string) ?? "";
  } catch {
    return raw;
  }
}

const enc = new TextEncoder();
async function hmacHex(secret: string, message: string): Promise<string> {
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = new Uint8Array(await crypto.subtle.sign("HMAC", key, enc.encode(message)));
  return Array.from(sig).map((b) => b.toString(16).padStart(2, "0")).join("");
}
function sameText(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}

// Messages that come from our own booking rules are safe to show to the guest.
function guestMessage(m: string): string {
  const safe = [
    "Choose", "Enter", "Check the", "This boat", "This was just booked", "No room", "This option", "Booking for today",
    "You already have", "Invalid", "Number of guests",
  ];
  return safe.some((s) => m.startsWith(s)) ? m : "We could not start your booking. Please try again or call us.";
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json(405, { error: "Use POST." });
  try {
    const url = Deno.env.get("SUPABASE_URL") ?? "";
    const key = secretKey();
    const keyId = Deno.env.get("RAZORPAY_KEY_ID") ?? "";
    const keySecret = Deno.env.get("RAZORPAY_KEY_SECRET") ?? "";
    const hookSecret = Deno.env.get("RAZORPAY_WEBHOOK_SECRET") ?? "";
    const api = Deno.env.get("RAZORPAY_API_URL") ?? "https://api.razorpay.com";
    if (!url || !key) return json(500, { error: "The function is missing its Supabase keys." });
    const admin = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });

    const raw = await req.text();

    // ---- Razorpay webhook ----
    const hookSig = req.headers.get("x-razorpay-signature");
    if (hookSig) {
      if (!hookSecret) return json(500, { error: "Webhook secret is not set." });
      if (!sameText(await hmacHex(hookSecret, raw), hookSig)) return json(400, { error: "Bad signature." });
      const ev = JSON.parse(raw || "{}");
      if (ev.event === "payment.captured" || ev.event === "order.paid") {
        const pay = ev.payload?.payment?.entity;
        const orderId = pay?.order_id ?? ev.payload?.order?.entity?.id;
        if (pay?.id && orderId) {
          const { error } = await admin.rpc("confirm_online_payment", { p_order_id: orderId, p_payment_id: pay.id });
          // An unknown order is not ours (or not a website booking). Say OK so Razorpay stops retrying.
          if (error && !/Unknown payment order/i.test(error.message)) {
            console.error("webhook confirm failed", error.message);
            return json(500, { error: "Could not record the payment yet." });   // Razorpay will retry
          }
        }
      }
      return json(200, { ok: true });
    }

    const body = JSON.parse(raw || "{}");

    // ---- Guest finished paying ----
    if (body.action === "confirm") {
      if (!keySecret) return json(500, { error: "Online payment is not switched on yet." });
      const orderId = String(body.razorpay_order_id ?? "");
      const payId = String(body.razorpay_payment_id ?? "");
      const sig = String(body.razorpay_signature ?? "");
      if (!orderId || !payId || !sig) return json(400, { error: "Missing payment details." });
      if (!sameText(await hmacHex(keySecret, orderId + "|" + payId), sig)) {
        return json(400, { error: "We could not verify this payment. If money was taken, call us with your booking reference." });
      }
      const { data, error } = await admin.rpc("confirm_online_payment", { p_order_id: orderId, p_payment_id: payId });
      if (error) {
        console.error("confirm failed", error.message);
        return json(500, { error: "Your payment was received but we could not confirm the booking yet. Please call us. We will not lose it." });
      }
      return json(200, { ok: true, result: data });
    }

    // ---- Start a booking and a payment ----
    if (body.action === "start") {
      if (!keyId || !keySecret) return json(503, { error: "Online payment is not switched on yet. Please call us to book." });
      const { data: rows, error } = await admin.rpc("create_online_booking", {
        p_boat: Number(body.boat_id), p_scope: body.scope, p_type: body.trip_type, p_ac: !!body.ac, p_date: body.date,
        p_name: body.name, p_phone: body.phone, p_email: body.email ?? null, p_guests: Number(body.guests),
        p_food: body.food, p_decor: body.decor ?? "none", p_notes: body.notes ?? null, p_state: body.state ?? null,
        p_pay: body.pay,
      });
      if (error || !rows?.length) return json(400, { error: guestMessage(error?.message ?? "") });
      const bk = rows[0];

      const res = await fetch(api + "/v1/orders", {
        method: "POST",
        headers: { "Content-Type": "application/json", Authorization: "Basic " + btoa(keyId + ":" + keySecret) },
        body: JSON.stringify({
          amount: Math.round(Number(bk.amount_due) * 100), currency: "INR", receipt: bk.ref,
          notes: { booking: bk.ref },
        }),
      });
      const order = await res.json().catch(() => ({}));
      if (!res.ok || !order.id) {
        console.error("razorpay order failed", res.status, JSON.stringify(order).slice(0, 300));
        await admin.rpc("release_online_hold", { p_booking: bk.booking_id });
        return json(502, { error: "The payment service did not respond. Please try again in a minute." });
      }
      const { error: oe } = await admin.from("online_orders")
        .insert({ booking_id: bk.booking_id, razorpay_order_id: order.id, amount: bk.amount_due });
      if (oe) {
        console.error("order save failed", oe.message);
        await admin.rpc("release_online_hold", { p_booking: bk.booking_id });
        return json(500, { error: "Something went wrong. Please try again." });
      }
      return json(200, {
        ok: true, ref: bk.ref, total: bk.total, amount_due: bk.amount_due, hold_expires_at: bk.hold_expires_at,
        order_id: order.id, amount_paise: Math.round(Number(bk.amount_due) * 100), key_id: keyId,
      });
    }

    return json(400, { error: "Unknown action." });
  } catch (e) {
    console.error("guest-api failed", e instanceof Error ? e.message : e);
    return json(500, { error: "Something went wrong. Please try again." });
  }
});

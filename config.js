// Fill these two values from Supabase: Project Settings > API.
// SUPABASE_ANON_KEY holds the Publishable key (sb_publishable_...). It is safe to publish.
// NEVER paste the "service_role" key here.
window.APP_CONFIG = {
  BRAND_NAME: "My Trip House Boat",
  SUPABASE_URL: "https://ragpsblymzpqkkkldrit.supabase.co",
  SUPABASE_ANON_KEY: "sb_publishable_F6j7Rd_JPTnbPFUkSCrI_A_pJyy8cqo",
  // Names of the two server functions you deployed in Supabase (Edge Functions).
  // Supabase may give them random names. Type the exact names here.
  USERS_FUNCTION: "hyper-responder",   // adds staff and agent logins (the Team tab)
  GUEST_FUNCTION: "guest-api"          // online booking and Razorpay payment on the guest website
};

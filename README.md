# Houseboat booking

Booking system for a Kerala houseboat company.

| Part | Where | Status |
|---|---|---|
| Clickable prototype (browser-only demo) | `index.html` | Done |
| Office / admin site (admin, staff, agent logins) | `admin/index.html` | Done |
| Database, rules and security | `supabase/` | Done and tested |
| Guest booking website with online payment | – | Next stage |

## What the office site does

- **Admin:** boats (name, 1 to 15 rooms, AC yes/no, photo), base prices, weekend / season / single-date price changes, advance %, agent discount, team accounts, bookings, calendar, reports.
- **Staff:** calendar, create bookings, edit guest details, record payments, cancel.
- **Agent:** calendar, create bookings at the lower agent rate, see only their own bookings, ask the office to cancel.

Booking rules are enforced in the database, so they cannot be bypassed from the website:

- Any booking (full time or day cruise) on a date blocks the same slot for the whole day.
- If any room is booked, the entire boat cannot be booked that date. If the entire boat is booked, no room can be booked.
- Booking is for one night or one day cruise, priced by check-in date. Missing price means it cannot be booked.
- Two people booking at the same moment: only one succeeds.

## One-time setup (about 30 minutes)

### 1. Create the database (Supabase, free plan)

1. Sign up at supabase.com and click **New project**. Pick a name, set a database password (save it somewhere safe) and choose the **Mumbai (ap-south-1)** region.
2. When the project is ready, open **SQL Editor** and click **New query**.
3. On GitHub open `supabase/01_schema.sql`, click the **Copy raw file** button, paste into the editor and click **Run**. You should see "Success".
4. Do the same with `supabase/02_storage.sql` (for boat photos).
5. If sign-in later says it cannot load your profile, run `supabase/04_grants.sql` the same way (it is already part of `01_schema.sql` in newer copies).

### 2. Create your admin login

1. In Supabase open **Authentication**, then **Users**, then **Add user**, then **Create new user**.
2. Enter your email and a strong password. Tick **Auto Confirm User**. Click **Create user**.
3. Open `supabase/03_first_admin.sql`, replace `YOUR-EMAIL@example.com` with that email, paste into a new SQL query and **Run**.
4. Recommended: **Authentication**, then **Sign In / Providers** (or **Settings**), and switch **off** "Allow new users to sign up". Staff and agents are added by you (see Team screen).

### 3. Connect the site to the database

1. In Supabase open **Project Settings**, then **API Keys**. Copy the **Publishable key** (it starts with `sb_publishable_`). Older projects call this the "anon public" key. It is safe to publish.
2. Open **Project Settings**, then **Data API** (or click the green **Connect** button at the top) and copy the **Project URL**. It looks like `https://abcdxyz.supabase.co`.
3. On GitHub open `config.js`, click the pencil icon, paste the two values between the quotes, and click **Commit changes**.
4. Never use the **Secret key** (or the old `service_role` key) here. Anyone could read it.

### 4. Open the office site

After a minute, go to `https://YOUR-GITHUB-NAME.github.io/houseboat-booking/admin/` and sign in.

Then, as admin:
1. **Boats**: add your boats.
2. **Prices**: set base prices for each boat.
3. **Seasons & settings**: set the advance %, agent discount, weekend days, peak seasons and festival dates.
4. **Team**: add staff and agents. This needs the one-time step "Turn on adding logins" below.

## Turn on adding logins (one time)

This lets the admin create staff and agent logins and reset passwords from the Team tab. It needs a small server function, because the browser must never hold the powerful secret key.

1. In Supabase, open the SQL Editor, New query, paste `supabase/07_user_management.sql`, Run. (Fresh installs that ran the latest `01_schema.sql` and `04_grants.sql` already have this, but running it again is harmless.)
2. Open Edge Functions, Deploy a new function, Via Editor.
3. Supabase may give it a random name such as `hyper-responder`. Either is fine, but the name must match the one used in `admin/index.html` (search for `functions.invoke`). The site currently expects `hyper-responder`.
4. Delete the sample code, paste in everything from `supabase/functions/manage-users/index.ts`, and Deploy.
5. Open the function's Details tab and turn off "Verify JWT with legacy secret". The function checks for itself that the caller is a signed-in admin, so staff, agents and strangers are refused.
6. In the office site, sign in as admin, open Team, and add someone. You will see their password once. Share it with them.

If the Team tab says adding logins is not switched on, the function name is wrong or it is not deployed.

## Turn on the guest website (online booking and payment)

The guest website is the home page of this repository (`index.html`). Your office site stays at `/admin/`. Guests can see free dates and prices, book, and pay with Razorpay. Shikara, speed boat and tour package questions arrive in the **Enquiries** tab of the office site.

1. In the Supabase SQL Editor, run `supabase/10_guest_site.sql` (New query, paste, Run). If you have not run `08` and `09` yet, run those first.
2. Create a Razorpay account at razorpay.com. Start in **Test mode**. In the Razorpay dashboard go to Account & Settings, API keys, and generate a key. You get a Key ID (starts `rzp_test_`) and a Key Secret.
3. In Supabase open Edge Functions, **Secrets**, and add three secrets:
   - `RAZORPAY_KEY_ID`: the Key ID
   - `RAZORPAY_KEY_SECRET`: the Key Secret
   - `RAZORPAY_WEBHOOK_SECRET`: any long random text you make up (you will paste the same text into Razorpay in step 6)
4. Open Edge Functions, Deploy a new function, Via Editor. Paste everything from `supabase/functions/guest-api/index.ts` and Deploy. Turn off the Verify JWT toggle in the function's Details tab, because guests are not signed in.
5. Supabase may give the function a random name (for example `hyper-responder-2`). Open `config.js` in GitHub, click the pencil, and set `GUEST_FUNCTION` to the exact name. Commit the change.
6. In Razorpay go to Account & Settings, Webhooks, Add new webhook. The URL is `https://YOUR-PROJECT.supabase.co/functions/v1/YOUR-FUNCTION-NAME`. Use the secret from step 3 and tick `payment.captured` and `order.paid`. The webhook confirms a booking even if the guest closes the page after paying.
7. Make a test booking on the website with Razorpay's test card or UPI (Razorpay shows test details in the payment window). Check it appears in **Bookings** in the office site as "Customer, online".
8. Before real guests: read the Cancellation, Terms and Privacy pages (`js/data.js`), complete Razorpay's business verification, switch the Razorpay keys to **Live** (new Key ID and Secret in the Supabase secrets and a new live webhook), and add boat photos in the office site (Boats).

Notes:
- A boat is held for up to 30 minutes while the guest pays. Unpaid holds release themselves.
- If a guest pays after the hold ended and the boat was booked by someone else, the booking is not confirmed and a note "PAYMENT RECEIVED BUT BOOKING NOT CONFIRMED" is added to it (Bookings, Notes). Refund that guest from the Razorpay dashboard.
- Refunds and cancellations are still handled by hand.
- Phone numbers, address, FAQ, packages and the travel guide articles are in `js/data.js`. Edit them in GitHub (pencil icon).
- To use your own domain (mytripboathouse.com) with this site, set it in the repository Settings, Pages, Custom domain. Do this only when you are ready to replace your old website.

## Updating an existing database

If you set up the database before an update was added, run the update file once in Supabase (SQL Editor, New query, paste, Run). Your bookings are kept.

- `supabase/05_guest_details.sql`: adds state, date of birth and anniversary to the guest details.
- `supabase/06_calendar_prices.sql`: prices when you hover over the booking calendar.
- `supabase/07_user_management.sql`: lets the Team tab add logins (see "Turn on adding logins").
- `supabase/08_agent_mrp.sql`: agents see the customer price (MRP) next to their agent price. Bookings remember both.
- `supabase/09_checkin_notes.sql`: check-in and check-out buttons, and office notes on each booking.
- `supabase/10_guest_site.sql`: the guest website (online booking, Razorpay payment, enquiries). See "Turn on the guest website".
- `supabase/11_room_fill.sql`: single rooms go to a partly booked boat first (turn it on or off in the office site under Seasons & settings).

## Notes

- Payments are recorded by hand for now (cash, UPI, bank transfer). Online payment with Razorpay comes with the guest booking site.
- Cancelling frees the boat but does not calculate refunds. The refund policy will be added later.
- Passwords are reset by the admin in the Team tab (Reset password).
- The free Supabase plan is fine for testing. Check its current limits before going live with real guests.
- Do not put passwords or secret keys in this repository.
- Guest date of birth and anniversary are personal data. Only admin and staff, and the agent who made the booking, can see them.

## Developer notes

- `supabase/01_schema.sql`: tables, row-level security, and functions (`create_booking`, `record_payment`, `cancel_booking`, `availability`, `quote`, `occupancy`). The website never writes to the bookings table directly.
- Tested against PostgreSQL 16 with PostgREST and the real `supabase-js` client in a headless browser.

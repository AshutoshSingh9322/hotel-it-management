# Hotel IT Management — deployment setup

This is a responsive React application built around the two uploaded Novotel IT checklists. It uses Supabase for login, database, private photo/PDF storage and cross-device sync.

## Included
- Night IT System Health checklist: Wi-Fi speed tests for Summit, Carmichael, Flora, Altamount and Harbour; server room temperature/humidity; IFC8 interfaces; Hyper-V VMs; Simphony CAPS; Aruba controller.
- Night IT Assistant checklist: 9 workstations, 7 tablets and 9 printers, with ping / printer / paper checks, remarks and issue handover.
- Staff, manager and admin roles; manager approve/disapprove workflow with comments.
- Evidence attachments, private storage, signed links.
- Admin account creation with per-account passwords or a common password for accounts created in a batch (each account still has its own email/login).
- Admin-configurable 10-day retention anchor. Submitted checklists awaiting manager review are protected; expired records and stored evidence are removed by the daily cleanup job.

## 1. Create the cloud backend
1. Create a Supabase project at https://supabase.com.
2. Open SQL Editor and run all of `supabase/schema.sql`.
3. In Authentication settings, disable public sign-ups after you have created the initial administrator. Staff accounts should be created by the admin in the app.
4. Create the first admin user in Supabase Authentication → Users (Add user, email + password). Then run this SQL, replacing the email:
   `update public.profiles set role='admin' where email='YOUR_ADMIN_EMAIL';`
5. Deploy the Edge Function:
   `supabase functions deploy admin-create-user`
   It uses Supabase's built-in `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `SUPABASE_SERVICE_ROLE_KEY` secrets. Never put the service-role key in the browser app.
6. Enable the `pg_cron` extension in Supabase Dashboard → Database → Extensions. Then run:
   `select cron.schedule('cleanup-old-it-checklists','15 2 * * *', $$select public.cleanup_old_checklists();$$);`
   This runs daily at 02:15 UTC. Adjust the schedule to your preferred local time if needed.

## 2. Configure the app
1. Copy `.env.example` to `.env`.
2. Set `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY` from Supabase Project Settings → API.
3. Install Node.js 20+ and run:
   `npm install`
   `npm run dev`
4. Open the local address Vite prints. Sign in with the initial admin account.

## 3. Publish it online
1. Push this folder to a private GitHub repository.
2. Import the repository into https://vercel.com (or Netlify).
3. Set the same two `VITE_` environment variables in the hosting dashboard.
4. Deploy. The hosting provider will give you a live HTTPS URL that staff can open on mobile, tablets and PCs.

## Password behavior
The admin can choose to use one common password for multiple accounts being created, or assign a different password to each account. Every person still has an individual email identity so checklist authorship and approvals are auditable. Passwords are stored/verified by Supabase Auth; this app does not store plaintext passwords.

## Retention behavior
Admin can select 10 days from creation, submission, or manager review. A checklist with status `submitted` is deliberately excluded from deletion until a manager has reviewed it. Drafts expire 10 days after creation. Retention is permanent deletion, including uploaded evidence; make sure this policy is approved by hotel management before enabling the scheduled job.

## Important production checks
- Confirm with hotel management that cloud hosting and the uploaded operational data are permitted by hotel policy. Do not upload guest personal data or sensitive network/security details without authorization.
- Configure email/password recovery and MFA in Supabase Auth before production use.
- The current checklist app is a first release scaffold. Add your approved hotel branding, exact report export format, audit logging and manager notification integration before organization-wide rollout.
- The source documents contain some sample readings and statuses. This app starts with blank daily answers; it does not carry old report results into new checklists.

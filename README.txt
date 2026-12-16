THE SOUP CENSUS: standalone site

Files
  index.html      the app
  config.js       your Supabase project URL and key go here
  vendor/         the Supabase client library (v2.120.0), bundled so the site needs no other server
  img/            soup photos from Wikimedia Commons (credits are on the Method page)

Setup
  1. In Supabase, create a project.
  2. SQL Editor: paste soup-census-setup.sql, change the organizer passcode line, run it.
  3. Authentication settings: turn on anonymous sign-ins.
  4. Project settings > API: copy the project URL and the publishable (or anon) key into config.js.
  5. Upload this whole folder to a static host (for example Netlify Drop).
  6. Open the site, scroll to the bottom, use "Organizer sign-in" with your passcode.

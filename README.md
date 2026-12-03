# CAMFED Discourse Mobile SSO & Push

Custom Discourse plugin for Mastodon mobile SSO and Firebase push notifications.
Keep this plugin in its own Git repository.

## Backend handoff

The comparison below assumes production is running commit `17f90c6` from
November 2, 2026. Confirm the deployed commit before upgrading. The local
plugin checkout includes these later commits through `355c884`:

- `dae7d05`: more resilient profile sync and native Firebase push support.
- `2538759`: improved notification actor-name fallback.
- `3f8abe8`: chat reactions appear in Discourse notifications.
- `355c884`: `admin` and `moderator` boolean fields in the SSO auth response.

Native push covers eligible Discourse mentions, replies, and reactions. The
mobile app registers its FCM token against the signed-in Discourse session.
This plugin does not deliver Mastodon push notifications.

## Backend setup

1. Confirm the plugin commit currently deployed and select the target revision.
   If the plugin is already installed, update its existing repository entry;
   do not install a second copy.
2. If the plugin is not installed, add this repository's URL to the deployment.
   For a standard Docker deployment, add this under the existing
   `hooks.after_code` commands in `containers/app.yml`:
   ```yaml
   - git clone <PLUGIN_REPO_URL>
   ```
   Use the existing `/var/www/discourse/plugins` working directory.
3. Configure Firebase credentials as described below, then rebuild using the
   normal deployment process. Apply database migrations and restart both web and
   Sidekiq workers. The new migration creates `mastodon_mobile_push_devices`
   for device tokens and their associated user sessions.

## Firebase credentials

1. Use a Firebase Admin SDK service-account JSON for the same Firebase project
   as the target mobile build, with permission to send FCM messages. This is
   not the mobile `GoogleService-Info.plist` or `google-services.json`.
2. Store the key outside the repository and mount it into the Discourse web
   and Sidekiq runtimes. Only the runtime users should be able to read it.
   Do not commit the file or include its contents in logs or support messages.
3. Set this environment variable for **both web and Sidekiq**, using the path
   inside each runtime:
   ```env
   DISCOURSE_FCM_CREDENTIALS=/secure/firebase-service-account.json
   ```
4. Ensure Sidekiq can reach Google's OAuth and FCM HTTP v1 endpoints. Configure
   APNs in Firebase for iOS delivery. Restart both processes after changing
   credentials or environment variables.

## Deployment verification

1. Confirm the target plugin revision is deployed and the migration succeeded.
2. Confirm web and Sidekiq started successfully and can read the credentials
   file at the configured path.
3. Check Sidekiq logs for credential or FCM delivery errors. Do not include
   device tokens, access tokens, or service-account contents in reports.
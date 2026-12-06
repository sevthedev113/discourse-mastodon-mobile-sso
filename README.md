# CAMFED Discourse Mobile SSO & Push

Discourse plugin for Mastodon mobile sign-in and Firebase push notifications.

## Update the plugin

1. Replace the existing `discourse-mastodon-mobile-sso` plugin folder with this
   version, or update the existing Git checkout to the desired revision. Keep
   only one copy in the Discourse `plugins` folder.
2. Make sure your deployment configuration also uses this version; otherwise a
   rebuild may restore the old one. If adding it for the first time, clone
   `https://github.com/sevthedev113/discourse-mastodon-mobile-sso.git` into the
   Discourse `plugins` folder using your normal deployment configuration.
3. Configure Firebase below, then rebuild Discourse using your normal deployment
   process. Run database migrations and restart web and Sidekiq.

## Firebase push notifications

1. Use the Firebase Admin SDK service-account JSON file we provide. 
2. Store the JSON outside the repository, restrict access, and make it
   available to both Discourse web and Sidekiq. Never commit or share the key.
3. Set `DISCOURSE_FCM_CREDENTIALS` for both processes to the JSON file's path
   inside their runtime, for example:

   ```env
   DISCOURSE_FCM_CREDENTIALS=/secure/firebase-service-account.json
   ```

4. Ensure Sidekiq can reach Google's OAuth and FCM endpoints.

After deployment, check that the migration succeeded and both processes can
read the key. Check Sidekiq logs for delivery errors.

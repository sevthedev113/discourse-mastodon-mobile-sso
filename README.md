# CAMFED Discourse Mobile SSO & Push

Discourse plugin for Mastodon mobile sign-in and Firebase push notifications.

## Update the plugin

First confirm how this plugin is installed in the Discourse `plugins` folder,
then use **one** of the following methods.

### Option A: Update an existing Git checkout

If `plugins/discourse-mastodon-mobile-sso` is already a Git checkout of this
repository, pull the latest `main` branch on the Discourse server:

```bash
cd /path/to/discourse/plugins/discourse-mastodon-mobile-sso
git remote -v
git pull origin main
```

Check that `git remote -v` points to
`https://github.com/sevthedev113/discourse-mastodon-mobile-sso.git` before
pulling. Replace `/path/to/discourse` with the actual Discourse installation
path.

### Option B: Replace a manually downloaded plugin folder

If the plugin was installed by downloading or copying the files (not as a Git
checkout), download the latest version of this repository and replace the
existing `plugins/discourse-mastodon-mobile-sso` folder with the downloaded
folder. Ensure the final path is exactly
`plugins/discourse-mastodon-mobile-sso` (not a nested
`discourse-mastodon-mobile-sso/discourse-mastodon-mobile-sso` folder).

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

## Rebuild and restart

After updating the plugin and setting up the Firebase key:

1. Rebuild Discourse using your normal deployment process.
2. Run database migrations.
3. Restart Discourse web and Sidekiq.
4. Check that the migration succeeded and both processes can read the key.
   Check Sidekiq logs for delivery errors.

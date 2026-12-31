# CAMFED Discourse Mobile Plugin

Provides mobile sign-in, notifications, and community integration for Discourse. No Discourse core code changes are required.

## 1. Install the plugin

1. Download the repo from the GitHub link provided by the team.
2. Copy the `discourse-mastodon-mobile-sso` folder into the Discourse `plugins/` directory so the path is:

   ```text
   plugins/discourse-mastodon-mobile-sso
   ```

   Keep the plugin in your deployment source so it persists across rebuilds.
3. From the Discourse root, run the plugin tests:

   ```bash
   LOAD_PLUGINS=1 bundle exec rspec plugins/discourse-mastodon-mobile-sso/spec
   ```

4. Rebuild Discourse, run database migrations (required for the push device tokens table), and restart web and Sidekiq using your normal deployment process.
5. Confirm that `plugins/discourse-mastodon-mobile-sso` is still present after the rebuild.

## 2. Set up Firebase for push notifications

The team will provide the Firebase service-account JSON file separately.

1. Place the file at a secure, persistent path of your choice on the server, **outside** the plugin folder and repository (for example, `/run/secrets/camfed-firebase.json`).
   - It must persist across rebuilds.
   - Sidekiq must be able to read it (and web as well, if they run separately).
   - Restrict file permissions to the Discourse runtime user and administrators only.
2. Set the `DISCOURSE_FCM_CREDENTIALS` environment variable in the Discourse environment to the **file path**, not the JSON contents:

   ```env
   DISCOURSE_FCM_CREDENTIALS=/run/secrets/camfed-firebase.json
   ```

   If web and Sidekiq run separately, make both the file and the environment variable available to both processes.
3. Restart web and Sidekiq using your normal deployment process.

## Updates

To update the plugin in future, replace `plugins/discourse-mastodon-mobile-sso` in your deployment source with the new agreed version and repeat steps 3–6 of section 1. Keep the Firebase JSON file and `DISCOURSE_FCM_CREDENTIALS` unchanged.

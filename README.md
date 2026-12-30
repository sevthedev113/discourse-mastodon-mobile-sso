# CAMFED Discourse Mobile Plugin

Provides mobile sign-in, notifications and community integration for Discourse.

## 1. Deploy the plugin

1. Download the agreed plugin version from the GitHub link provided by the
   team.
2. Copy the `discourse-mastodon-mobile-sso` folder into the `plugins/`
   directory used by your Discourse deployment. The resulting path inside
   Discourse must be:

   ```text
   plugins/discourse-mastodon-mobile-sso
   ```

   Make sure your deployment keeps the plugin there after a rebuild.
3. From the Discourse root, in the Discourse environment, run the tests:

   ```bash
   LOAD_PLUGINS=1 bundle exec rspec plugins/discourse-mastodon-mobile-sso/spec
   ```

4. Rebuild Discourse, run migrations and restart web and Sidekiq using your
   normal deployment process. Confirm the plugin is still in the path above.
5. Test mobile sign-in. Deploy the plugin before the matching mobile app
   release.

For an update, replace the plugin folder in step 2 with the new agreed version
in your deployment source and repeat steps 3–5. Keep the Firebase file and
environment setting described below. No Discourse core code changes are
required.

## 2. Set up Firebase for push notifications

The team will provide the Firebase service-account JSON file separately.

1. Store the file securely outside the plugin and repository. Do not share its
   contents in tickets or logs.
2. Make the file available to Discourse at a persistent path, for example
   `/run/secrets/camfed-firebase.json`. The Sidekiq process must be able to
   read it. Restrict access to the Discourse runtime user and administrators.
3. Set `DISCOURSE_FCM_CREDENTIALS` in the Discourse environment to the file
   path, **not** the file contents. If web and Sidekiq run separately, make the
   file and setting available to both. Keep them in place across rebuilds.
4. Restart the affected processes using your normal deployment process.

# CAMFED Discourse Mobile Plugin

Provides CAMFED mobile sign-in, notifications, community membership and
moderation integration for Discourse.

## Deploy

CAMFED administrators manage site settings, staff access, group configuration
and service credentials separately. **DevOps only needs to deploy the plugin.**

1. Copy the complete `discourse-mastodon-mobile-sso` plugin folder into the
   Discourse installation's `plugins/` directory. The resulting path must be
   `plugins/discourse-mastodon-mobile-sso`.
2. From the Discourse root, run the plugin request tests:

   ```bash
   LOAD_PLUGINS=1 bundle exec rspec plugins/discourse-mastodon-mobile-sso/spec
   ```

3. Use the normal Discourse deployment process to rebuild, run migrations and
   restart the web and Sidekiq processes.
4. Deploy the plugin before the matching mobile app release.

No Discourse core code changes are required.

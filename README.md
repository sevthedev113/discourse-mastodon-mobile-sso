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

Private community cards use the group's uploaded flair image when configured
in Discourse. Groups without an uploaded image use the mobile app's default
community artwork.

Members who tap a private community open its chat directly. This needs an open
chat channel on a read-restricted category that the group can access. Without
one, the app shows the membership screen instead.

## Optional group-only discussions

Keep `mastodon_mobile_group_discussions` empty for category-wide discussions only.
Roll out per **channel**, not per shared category: channels in the same shared
category can have different members. Leave the shared category and existing
discussions unchanged. Start with a test channel, then enable other channels
once their reader groups have been verified. For each participating channel:

After DevOps deploys the plugin, a site administrator can do all of the
following in the browser. No console, database access or redeploy is needed.

1. Open the chat channel. In `/chat/c/<slug>/42`, the channel ID is `42`.
   Do not use the shared category ID or a message ID.
2. In **Groups** (`/g`), create a dedicated group for this channel. Disable
   public joining and membership requests. Do not assign trust levels, reuse
   this group in another mapping, or grant it access to other categories.
   While signed in as an administrator, open `/g/<group-name>.json` on the
   same site and read `group.id` (for example `17`). Use the group username,
   not its display name.
3. In **Categories**, create a separate top-level category. Before saving,
   open **Security**, remove Everyone, and grant **Create / Reply / See**
   exclusively to that group. In `/c/<slug>/93`, the category ID is `93`.
4. Open **Admin > Settings** (`/admin/site_settings`), search for
   `mastodon_mobile_group_discussions` (or `mastodon mobile group discussions`),
   and add one `channel_id:group_id:category_id` list item per channel, for
   example `42:17:93`. Save the list. Preserve existing entries. Use a unique
   channel and destination category per entry, and IDs from the current site,
   not from a local test environment.
5. Saving the mapping synchronizes eligible followers into the reader group.
   Reload the mobile channel list and reopen the composer. A signed-in
   follower of the open channel sees the channel and shared category names in
   All discussions. The composer only offers the channel if the member also
   has native permission to start discussions there.
6. Verify with a member and a non-member: the member can post and reopen the
   discussion; the non-member cannot open it from a direct link. If members
   still see only Category-wide, check that the plugin version is deployed
   and that the setting, membership and restricted category permissions match.

The chat roster is the source of truth for mapped groups. Normal joins and
leaves grant and revoke reader membership automatically; an existing or
manually changed roster is reconciled by Sidekiq every five minutes. Bulk
unfollows bypass model callbacks, so category visibility also checks active
chat membership before allowing non-admin access, including direct links. Native
category permissions still govern reading on the web, in search, and for
authorized staff. Do not manage the reader roster by hand.

Removing a mapping stops synchronization but does not change the existing
category permissions or empty its reader group. If retiring a mapping to
remove access, revoke the reader group's category access before removing the
entry. Keep existing local and production mappings when upgrading.

The app sends `title`, `raw`, `group_id` and `category_id` to
`POST /mobile_sso/channels/:channel_id/group-discussions.json`. The plugin
rechecks the destination, permissions and memberships before invoking native
post creation. Never retry a rejected private submission as category-wide.

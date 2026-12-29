# CAMFED Discourse Mobile SSO, Push and Moderation

Discourse plugin for Mastodon mobile sign-in, Firebase push, country groups,
private community requests and scoped moderation.

## DevOps checklist: moderation phases 1–3

1. Record the current plugin revision and site settings. Deploy the approved
   plugin revision **before** releasing the mobile build. Keep the plugin in a
   separate checkout from Discourse core. Include `lib/chat_reports_controller.rb`
   and its request specs as well as the updated deleted-message controller.
2. Confirm `mastodon_sso_host` points to the trusted HTTPS Mastodon origin.
   Check `mastodon_sso_staff_email_allowlist` against the current confirmed
   emails of intended staff. This permits mobile sign-in; it does not assign
   roles. Removing an entry does not terminate an existing session.
3. Rebuild, apply pending migrations and restart web and Sidekiq. The report
   queue and channel picker use existing Discourse data; they add no migration.
   The existing push-device migration is still required for push.
4. In a **test environment**, run from the Discourse root:

   ```bash
   LOAD_PLUGINS=1 bundle exec rspec plugins/discourse-mastodon-mobile-sso/spec
   ```

5. **Phase 1:** Verify `chat_enabled`, `chat_allowed_groups` and the pin feature
   `chat_pinned_messages` (an upcoming change in this checkout). Check
   `chat_pinning_messages_allowed_groups`, `chat_message_flag_allowed_groups`,
   `flag_post_allowed_groups` and `allow_flagging_staff`. Test channel and
   personal mutes, pins, deletion and restoration. Personal mute now includes
   active, approved members at trust level 0 on both web and mobile.
6. **Phase 2:** Use the group setup below. Test approval, rejection and access
   loss with different applicants and reviewers. Never copy group or channel
   IDs between environments without checking them.
7. **Phase 3:** Enable `mastodon_mobile_chat_review_enabled` in staging first.
   Test the report checks below and repeat with a member, a moderator and an
   admin. Verify logout, account switching, background/return and denied writes.
   Hold production rollout if access or cache cleanup fails. Test iOS and
   Android in both themes and English, French and Swahili.

**Rollback:** Turn off `mastodon_mobile_chat_review_enabled` to stop mobile
report reads and decisions. This does not disable native reporting, web review
or deleted chat access. To roll back plugin code, coordinate with the mobile
release, restore the previous compatible revision and rebuild/restart. Verify
sign-in and web moderation. Rollback does not undo recorded decisions or group
memberships. Do not log tokens, report content or private previews.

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

## Mobile report review: chat, topics and replies

`mastodon_mobile_chat_review_enabled` defaults to off. Restart Discourse after
updating the plugin. Test in staging before enabling it in production:

```bash
LOAD_PLUGINS=1 bundle exec rspec plugins/discourse-mastodon-mobile-sso/spec/requests/chat_reports_spec.rb
```

Use two private categories with different staff access. Verify scoped counts,
redaction, revocation, concurrent decisions and the native review history.
Staff must be able to chat, see the native review and moderate the actual
category channel. This does not narrow existing staff access by country.
Membership reviewers do not inherit moderation privileges.

`GET /mobile_sso/chat-reports.json` accepts optional `channel_id` and
`before_id`; `GET /mobile_sso/chat-reports/count.json` accepts `channel_id`.
Pass `include_forum=true` to both list and count for the mixed main queue.
Channel filters always select chat only. Forum items include `kind` (`topic`
or `reply`), `topic_id` and `topic_title` instead of channel fields.
List and detail responses include `author_username` from the reported content,
not the identity of the person who reported it.
`GET` and `PUT /mobile_sso/chat-reports/:id.json` require exactly one matching
`channel_id` for chat or `topic_id` for forum posts.
Send the integer `version` and an offered `decision` as JSON with session CSRF.
Conflicts return 409. Only `agree_and_keep_message`, `disagree` and `ignore`
are supported. Deleted content, DMs, private messages, whispers and approvals are excluded. Use web
review for complex cases, including flags that triggered an author silence.
Hidden forum posts are web-only for decisions. The mobile routes do not return
written reports, reporter identities, staff notes or transcripts. Check that a
second decision returns 409 and that the original reviewer remains in history.

## Deleted chat review

`GET /mobile_sso/deleted-message-channels.json` returns only IDs and titles for
category channels with soft-deleted messages that the signed-in staff member
can access. Select a channel to load previews via the existing
`GET /mobile_sso/channels/:channel_id/deleted-messages.json` endpoint.
Both routes require staff access and native chat permission. DMs are excluded.
In **Groups → Manage groups → Review tools → Deleted messages**, select a
channel and restore a test message using Discourse's native chat restore action.
Verify the channel disappears after the last deleted message is restored.
The picker is independent of the report review setting.

## Firebase push notifications

1. Use the Firebase Admin SDK service-account JSON file we provide. 
2. Store the JSON outside the repository, restrict access, and make it
   available to both Discourse web and Sidekiq. Never commit or share the key.
3. Set `DISCOURSE_FCM_CREDENTIALS` for both processes to the JSON file's path
   inside their runtime, for example:

   ```env
   DISCOURSE_FCM_CREDENTIALS=/secure/firebase-service-account.json
   ```

4. Ensure Sidekiq can reach Google's OAuth and FCM endpoints. Enable
   `mastodon_mobile_push_enabled` only after the credentials are available.

## My Country Group

Create the country channels under the `country-group` category. In Discourse
admin settings, add one entry per channel to `mastodon_mobile_country_groups`,
using an uppercase ISO country code and the chat channel ID, such as `KE:42`.
Use the IDs from the deployment where the setting is configured.

The mobile app shows the member’s profile country group by default if the
channel is available to them. Members can change the group from **Groups →
Manage groups → Choose my country group**. Explicit choices are stored with the Discourse account.
Opening the default group leaves membership up to the member. Changing the
choice keeps existing memberships.

## Restricted group membership pilot

Deploy the plugin before releasing the mobile UI. The pilot is disabled by default.
Configure it in Discourse admin settings using IDs from that server.

1. Create a manual community group with **Who can see this group?** set to
   public or signed-in users. Keep direct joining off. Assign at least one
   owner and enable membership requests. Use the group for the intended private
   category permissions only. Check for any other permissions or private spaces
   attached to the group before enabling it in the app.
2. Create a separate, admin-managed group for delegated reviewers. Turn off
   self-join, membership requests, and automatic membership. Add the reviewers
   as ordinary members. Choose accounts that cannot already edit membership
   for the pilot group, and leave the reviewer group out of the private
   category's access rules.
3. Set `mastodon_mobile_restricted_group_id` to the community group ID and
   `mastodon_mobile_restricted_group_reviewers_id` to the reviewer group ID.
   In `mastodon_mobile_restricted_group_access`, describe everything granted
   by joining, such as `the private mentoring forum and its chat channel.`
   The app displays this text before a request or approval. Update it when
   permissions change.

For each additional community, repeat steps 1–2 and add an entry in
`mastodon_mobile_restricted_groups`, for example:

```json
[
  {"group_id": 21, "reviewers_id": 22, "access": "The private leadership forum and its chat channel."}
]
```

Use the IDs from your deployment, do not repeat the legacy pilot ID, and do
not list reviewer groups as joinable communities. Each entry has its own
reviewer team. A moderator role alone does not grant mobile review access.

Signed-in members find each group under **Groups → Explore groups → Private communities** and include a reason when
requesting access. Discourse sends its usual private message to group owners,
and delegated reviewers can read the reason under **Groups → Manage groups →
Review tools → Review group requests**. Reviewers can
approve or reject a pending request individually. Approval grants membership,
which makes the protected categories available through their existing access
rules without a second join step. Enable native **Automatically join users** on
each intended chat channel to have Discourse also join eligible users when
they are added to the group. This applies to all eligible users for that
channel, not just mobile applicants. Approved requests send a Discourse membership notification. Decisions
appear in the staff action log with the reviewer, group, request and applicant
IDs. Approvals that add a member also appear in group history.

On a test deployment, submit twice as a member and verify there is one pending
request. As a reviewer, approve it and check that only the intended private
category opens for that member. Reject a second request and verify its applicant
still has no access. Remove a reviewer's delegation with a confirmation open
and verify the write is denied. Check competing decisions from two reviewer
accounts. Set `mastodon_mobile_restricted_group_id` to `0` and clear
`mastodon_mobile_restricted_groups` to disable the mobile
pilot. Existing requests can still be handled through Discourse web.

## Rebuild and restart

After updating the plugin and setting up the Firebase key:

1. Rebuild Discourse using your normal deployment process.
2. Run database migrations.
3. Restart Discourse web and Sidekiq.
4. Check that the migration succeeded and both processes can read the key.
   Check Sidekiq logs for delivery errors.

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

## My Country Group

Create the country channels under the `country-group` category. In Discourse
admin settings, add one entry per channel to `mastodon_mobile_country_groups`,
using an uppercase ISO country code and the chat channel ID, such as `KE:42`.
Use the IDs from the deployment where the setting is configured.

The mobile app shows the member’s profile country group by default if the
channel is available to them. Members can change the group from **Settings →
My country group**. Explicit choices are stored with the Discourse account.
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

Signed-in members find each group under **Groups → Private communities** and include a reason when
requesting access. Discourse sends its usual private message to group owners,
and delegated reviewers can read the reason in the mobile queue. Reviewers can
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

# frozen_string_literal: true

RSpec.describe DiscourseMastodonMobileSso::ChatReportsController do
  fab!(:moderator)
  fab!(:channel, :chat_channel)
  fab!(:message) { Fabricate(:chat_message, chat_channel: channel, message: "Test message") }
  fab!(:report) { Fabricate(:chat_reviewable_message, target: message) }
  let(:path) { "/mobile_sso/chat-reports" }
  let(:item) { "#{path}/#{report.id}.json" }
  let(:decision) do
    { channel_id: channel.id, decision: "agree_and_keep_message", version: report.version }
  end

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    SiteSetting.mastodon_mobile_chat_review_enabled = true
  end

  it "mixes native topic and reply flags with chat only in the opted-in main queue" do
    author = Fabricate(:user)
    flagger = Fabricate(:user, refresh_auto_groups: true)
    first = Fabricate(:post, user: author)
    reply = Fabricate(:post, topic: first.topic, user: author)
    opening = PostActionCreator.spam(flagger, first, flag_topic: true).reviewable
    response_flag = PostActionCreator.spam(flagger, reply).reviewable
    sign_in(moderator)
    get "#{path}/count.json", params: { include_forum: true }
    expect(response.parsed_body["count"]).to eq(3)
    get "#{path}/count.json", params: { include_forum: true, channel_id: channel.id }
    expect(response.parsed_body["count"]).to eq(1)
    get "#{path}/count.json"
    expect(response.parsed_body["count"]).to eq(1)
    stub_const(described_class, "PAGE_SIZE", 2) do
      get "#{path}.json", params: { include_forum: true }
      rows = response.parsed_body["reviewables"]
      expect(rows.pluck("kind")).to eq(%w[reply topic])
      expect(rows.pluck("topic_id").uniq).to eq([first.topic_id])
      expect(rows.pluck("author_username").uniq).to eq([author.username])
      expect(response.body).not_to include(flagger.username)
      expect(response.parsed_body["next_id"]).to eq(opening.id)
      get "#{path}.json", params: { include_forum: true, before_id: opening.id }
      expect(response.parsed_body["reviewables"].sole["id"]).to eq(report.id)
    end
    url = "#{path}/#{response_flag.id}.json"
    get url, params: { channel_id: channel.id }
    expect(response.status).to eq(404)
    get url, params: { topic_id: first.topic_id }
    expect(response.parsed_body["actions"]).to match_array(%w[agree_and_keep_message disagree ignore])
    params = { topic_id: first.topic_id, version: response_flag.version, decision: "disagree" }
    put url, params: params.merge(topic_id: first.topic_id + 1), as: :json
    expect(response.status).to eq(404)
    put url, params: params, as: :json
    expect(response.status).to eq(200)
    expect(response_flag.reload).to be_rejected
    expect(reply.reload.deleted_at).to be_nil
    expect(opening.reload).to be_pending
    put "#{path}/#{opening.id}.json",
        params: { topic_id: first.topic_id, decision: "ignore", version: opening.version },
        as: :json
    expect(response.status).to eq(200)
    expect(opening.reload).to be_ignored
    expect(first.reload.deleted_at).to be_nil
  end

  it "does not undo a forum post hide when a reviewer confirms a stale decision" do
    sign_in(moderator)
    flag = Fabricate(:reviewable_flagged_post)
    flag.target.update!(hidden: true)
    url = "#{path}/#{flag.id}.json"
    get url, params: { topic_id: flag.topic_id }
    expect(response.parsed_body["actions"]).to eq([])
    put url, params: { topic_id: flag.topic_id, version: flag.version, decision: "disagree" }, as: :json
    expect(response.status).to eq(403)
    expect(flag.reload).to be_pending
    expect(flag.target).to be_hidden
  end

  it "excludes private messages, deleted posts and newly restricted topics" do
    sign_in(moderator)
    Fabricate(:reviewable_flagged_post, topic: Fabricate(:private_message_topic))
    deleted = Fabricate(:reviewable_flagged_post)
    deleted.target.trash!(moderator)
    flag = Fabricate(:reviewable_flagged_post)
    url = "#{path}/#{flag.id}.json"
    get url, params: { topic_id: flag.topic_id }
    expect(response.status).to eq(200)
    flag.topic.update_column(:category_id, Fabricate(:private_category, group: Fabricate(:group)).id)
    get "#{path}/count.json", params: { include_forum: true }
    expect(response.parsed_body["count"]).to eq(1)
    get url, params: { topic_id: flag.topic_id }
    expect(response.status).to eq(404)
    put url, params: { topic_id: flag.topic_id, version: flag.version, decision: "ignore" }, as: :json
    expect(response.status).to eq(404)
    expect(flag.reload).to be_pending
  end

  it "denies guests, members and disabled deployments" do
    get "#{path}.json"
    expect(response.status).to eq(403)
    sign_in(Fabricate(:user))
    put item, params: decision, as: :json
    expect(response.status).to eq(403)
    sign_in(moderator)
    SiteSetting.mastodon_mobile_chat_review_enabled = false
    get "#{path}/count.json"
    expect(response.status).to eq(403)
    expect(report.reload).to be_pending
  end

  it "scopes before pagination and count and returns only redacted fields" do
    sign_in(moderator)
    other = Fabricate(:chat_reviewable_message)
    dm = Fabricate(:chat_message, chat_channel: Fabricate(:direct_message_channel))
    Fabricate(:chat_reviewable_message, target: dm)
    report.update!(payload: { message_cooked: "private transcript" })
    stub_const(described_class, "PAGE_SIZE", 1) do
      get "#{path}.json", params: { channel_id: channel.id }
      expect(response.status).to eq(200)
      expect(response.parsed_body["next_id"]).to be_nil
      expect(response.parsed_body["reviewables"].sole["id"]).to eq(report.id)
      expect(response.parsed_body["reviewables"].sole["author_username"]).to eq(message.user.username)
      get "#{path}/count.json"
      expect(response.parsed_body["count"]).to eq(2)
      get "#{path}.json"
      expect(response.parsed_body["next_id"]).to eq(other.id)
      get "#{path}.json", params: { before_id: other.id }
      expect(response.parsed_body["reviewables"].sole["id"]).to eq(report.id)
    end
    get item, params: { channel_id: channel.id }
    expect(response.parsed_body.keys).to match_array(
      %w[id version channel_id channel_title author_username created_at excerpt reasons actions],
    )
    expect(response.parsed_body["excerpt"]).to eq("Test message")
    expect(response.parsed_body["actions"]).to match_array(
      %w[agree_and_keep_message disagree ignore],
    )
    expect(response.headers["Cache-Control"]).to include("no-store")
  end

  it "rejects mismatched channels, destructive actions and stale decisions" do
    sign_in(moderator)
    put item, params: decision.merge(channel_id: Fabricate(:chat_channel).id), as: :json
    expect(response.status).to eq(404)
    put item, params: decision.merge(decision: "agree_and_delete"), as: :json
    expect(response.status).to eq(403)
    put item, params: decision.merge(version: report.version + 1), as: :json
    expect(response.status).to eq(409)
    expect(report.reload).to be_pending
    expect(message.reload.deleted_at).to be_nil
  end

  it "records the actual reviewer once without deleting the message" do
    sign_in(moderator)
    put item, params: decision, as: :json
    expect(response.status).to eq(200)
    expect(report.reload).to be_approved
    history = report.reviewable_histories.transitioned.sole
    expect(history.created_by_id).to eq(moderator.id)
    expect(history).to be_approved
    expect(history.created_at).to be_present
    expect(history.edited).to be_nil
    expect(message.reload.deleted_at).to be_nil
    put item, params: decision.merge(decision: "ignore"), as: :json
    expect(response.status).to eq(409)
    expect(report.reload).to be_approved
  end

  it "reviews a native flag without exposing its reporter or changing the message" do
    flagger = Fabricate(:user, refresh_auto_groups: true)
    channel.add(flagger)
    target = Fabricate(:chat_message, chat_channel: channel)
    channel.add(target.user)
    result =
      Chat::ReviewQueue.new.flag_message(target, flagger.guardian, ReviewableScore.types[:spam])
    native = result.fetch(:reviewable)
    sign_in(moderator)
    url = "#{path}/#{native.id}.json"
    get url, params: { channel_id: channel.id }
    expect(response.parsed_body["reasons"]).to eq(["spam"])
    expect(response.parsed_body["author_username"]).to eq(target.user.username)
    expect(response.body).not_to include(flagger.username)
    put url, params: decision.merge(version: native.version, decision: "ignore"), as: :json
    expect(response.status).to eq(200)
    expect(native.reload).to be_ignored
    expect(target.reload.deleted_at).to be_nil
  end

  it "excludes deleted targets and reports outside native moderator visibility" do
    sign_in(moderator)
    Fabricate(:chat_reviewable_message, reviewable_by_moderator: false)
    message.trash!(moderator)
    get "#{path}/count.json"
    expect(response.parsed_body["count"]).to eq(0)
    put item, params: decision, as: :json
    expect(response.status).to eq(404)
    expect(report.reload).to be_pending
  end

  it "denies staff with an existing silence after a role change" do
    moderator.update!(silenced_till: 1.hour.from_now)
    sign_in(moderator)
    get "#{path}.json"
    expect(response.status).to eq(403)
    put item, params: decision, as: :json
    expect(response.status).to eq(403)
    expect(report.reload).to be_pending
  end

  it "excludes revoked private categories before counting or paging and rechecks each item" do
    group = Fabricate(:group)
    group.add(moderator)
    private_channel = Fabricate(:private_category_channel, group: group)
    private_channel.add(moderator)
    target = Fabricate(:chat_message, chat_channel: private_channel)
    private_report = Fabricate(:chat_reviewable_message, target: target)
    url = "#{path}/#{private_report.id}.json"
    sign_in(moderator)
    get url, params: { channel_id: private_channel.id }
    expect(response.status).to eq(200)
    group.remove(moderator)
    get "#{path}/count.json", params: { channel_id: private_channel.id }
    expect(response.parsed_body["count"]).to eq(0)
    get "#{path}/count.json"
    expect(response.parsed_body["count"]).to eq(1)
    stub_const(described_class, "PAGE_SIZE", 1) do
      get "#{path}.json"
      expect(response.parsed_body["reviewables"].sole["id"]).to eq(report.id)
      expect(response.parsed_body["next_id"]).to be_nil
    end
    get url, params: { channel_id: private_channel.id }
    expect(response.status).to eq(404)
    put url,
        params: decision.merge(channel_id: private_channel.id, version: private_report.version),
        as: :json
    expect(response.status).to eq(404)
    expect(private_report.reload).to be_pending
  end

  it "leaves penalty reversals on web even if a stale client submits disagree" do
    sign_in(moderator)
    UserSilencer.silence(
      message.user,
      Discourse.system_user,
      silenced_till: 1.hour.from_now,
      reason: "Spam",
      reviewable_id: report.id,
    )
    get item, params: { channel_id: channel.id }
    expect(response.parsed_body["actions"]).to eq([])
    put item, params: decision.merge(decision: "disagree"), as: :json
    expect(response.status).to eq(403)
    expect(message.user.reload).to be_silenced
    expect(report.reload).to be_pending
  end
end

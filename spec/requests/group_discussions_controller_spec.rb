# frozen_string_literal: true

RSpec.describe DiscourseMastodonMobileSso::GroupDiscussionsController do
  fab!(:user, :trust_level_2)
  fab!(:channel, :chat_channel)
  fab!(:group)
  fab!(:category)

  let(:path) { "/mobile_sso/channels/#{channel.id}/group-discussions.json" }
  let(:payload) do
    {
      category_id: category.id,
      group_id: group.id,
      title: "Planning the next community workshop",
      raw: "Please suggest a suitable date for our next workshop."
    }
  end

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    SiteSetting.create_topic_allowed_groups = Group::AUTO_GROUPS[:everyone]
    category.set_permissions(group => :full)
    category.save!
    SiteSetting.mastodon_mobile_group_discussions =
      "#{channel.id}:#{group.id}:#{category.id}"
    channel.add(user)
    sign_in(user)
  end

  it "advertises the destination and creates a discussion only in the restricted category" do
    get "/chat/api/me/channels.json"
    row =
      response.parsed_body["public_channels"].find do |item|
        item["id"] == channel.id
      end
    expect(row["group_discussions"]).to include(
      "category_id" => category.id,
      "group_id" => group.id
    )

    post path, params: payload.merge(category: channel.chatable_id), as: :json
    expect(response.status).to eq(200)
    discussion = Topic.find(response.parsed_body.fetch("topic_id"))
    expect(discussion.category_id).to eq(category.id)
    expect(Guardian.new(Fabricate(:user)).can_see?(discussion)).to be(false)
  end

  it "rejects a stale destination without creating a public discussion" do
    expect {
      post path,
           params: payload.merge(category_id: channel.chatable_id),
           as: :json
    }.not_to change(Topic, :count)
    expect(response.status).to eq(403)
  end

  it "does not offer or accept an unmapped audience" do
    SiteSetting.mastodon_mobile_group_discussions = ""
    get "/chat/api/me/channels.json"
    row =
      response.parsed_body["public_channels"].find do |item|
        item["id"] == channel.id
      end
    expect(row).not_to have_key("group_discussions")
    post path, params: payload, as: :json
    expect(response.status).to eq(403)
  end

  it "rejects a public destination even for an existing group member" do
    category.set_permissions(everyone: :full)
    category.save!
    post path, params: payload, as: :json
    expect(response.status).to eq(403)
  end

  it "checks group membership again on submission" do
    group.remove(user)
    post path, params: payload, as: :json
    expect(response.status).to eq(403)
  end

  it "rejects a user no longer following the channel" do
    expect(group.users.exists?(user.id)).to be(true)
    discussion = Fabricate(:topic, category:)
    get "/t/#{discussion.id}.json"
    expect(response.status).to eq(200)
    expect(response.parsed_body["mobile_group_audience_name"]).to eq(
      channel.name
    )

    delete "/chat/api/channels/#{channel.id}/memberships/me", as: :json
    expect(response.status).to eq(200)
    expect(group.users.exists?(user.id)).to be(false)
    get "/t/#{discussion.id}.json"
    expect(response.status).to eq(404)
    post path, params: payload, as: :json
    expect(response.status).to eq(403)

    post "/chat/api/channels/#{channel.id}/memberships/me", as: :json
    expect(response.status).to eq(200)
    get "/t/#{discussion.id}.json"
    expect(response.status).to eq(200)
  end

  it "reconciles existing followers on configuration and repairs drift" do
    other = Fabricate(:user, trust_level: 2)
    SiteSetting.mastodon_mobile_group_discussions = ""
    channel.add(other)
    expect(group.users.exists?(other.id)).to be(false)

    SiteSetting.mastodon_mobile_group_discussions =
      "#{channel.id}:#{group.id}:#{category.id}"
    expect(group.users.exists?(other.id)).to be(true)
    channel
      .user_chat_channel_memberships
      .where(user: other)
      .update_all(following: false)
    Jobs::MobileGroupDiscussionMembershipSync.new.execute({})
    expect(group.users.exists?(other.id)).to be(false)
  end

  it "denies a direct discussion link immediately after a bulk unfollow" do
    discussion = Fabricate(:topic, category:)
    channel
      .user_chat_channel_memberships
      .where(user: user)
      .update_all(following: false)
    expect(group.users.exists?(user.id)).to be(true)
    get "/t/#{discussion.id}.json"
    expect(response.status).to eq(404)
    post path, params: payload, as: :json
    expect(response.status).to eq(403)
  end

  it "lets followers read without granting permission to start a discussion" do
    SiteSetting.create_topic_allowed_groups = Group::AUTO_GROUPS[:staff]
    get "/chat/api/me/channels.json"
    row =
      response.parsed_body["public_channels"].find do |item|
        item["id"] == channel.id
      end
    expect(row.fetch("group_discussions")).to include(
      "category_id" => category.id,
      "can_create" => false
    )
    get "/t/#{Fabricate(:topic, category:).id}.json"
    expect(response.status).to eq(200)
    post path, params: payload, as: :json
    expect(response.status).to eq(403)
  end

  it "does not sync a reader group reused by another channel" do
    other_channel = Fabricate(:chat_channel)
    other = Fabricate(:user, trust_level: 2)
    SiteSetting.mastodon_mobile_group_discussions =
      "#{channel.id}:#{group.id}:#{category.id}|#{other_channel.id}:#{group.id}:999"
    channel.add(other)
    expect(group.users.exists?(other.id)).to be(false)
  end

  it "disables a category shared with another group" do
    category.set_permissions(group => :full, Fabricate(:group) => :readonly)
    category.save!
    post path, params: payload, as: :json
    expect(response.status).to eq(403)
  end
end

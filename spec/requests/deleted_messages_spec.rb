# frozen_string_literal: true

RSpec.describe DiscourseMastodonMobileSso::DeletedMessagesController do
  fab!(:channel, :chat_channel)
  fab!(:moderator)
  fab!(:message) do
    Fabricate(:chat_message, chat_channel: channel, message: "Test removal")
  end

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    message.trash!(moderator)
  end

  def path_for(target)
    "/mobile_sso/channels/#{target.id}/deleted-messages.json"
  end

  it "denies guests and members" do
    get "/mobile_sso/deleted-message-channels.json"
    expect(response.status).to eq(403)
    get path_for(channel)
    expect(response.status).to eq(403)
    sign_in(Fabricate(:user))
    get path_for(channel)
    expect(response.status).to eq(403)
    get "/mobile_sso/deleted-message-channels.json"
    expect(response.status).to eq(403)
  end

  it "lists accessible category channels once with no deleted content and drops restored channels" do
    group = Fabricate(:group)
    private_channel = Fabricate(:private_category_channel, group: group)
    dm = Fabricate(:direct_message_channel)
    [private_channel, dm, channel].each do |target|
      Fabricate(:chat_message, chat_channel: target).trash!(moderator)
    end
    Fabricate(:chat_message)
    sign_in(moderator)
    path = "/mobile_sso/deleted-message-channels.json"
    get path
    expect(response.status).to eq(200)
    expect(response.headers["Cache-Control"]).to include("no-store")
    expect(response.parsed_body["channels"]).to eq(
      [{ "id" => channel.id, "title" => channel.title(moderator) }],
    )
    group.add(moderator)
    get path
    expect(response.parsed_body["channels"].pluck("id")).to match_array([channel.id, private_channel.id])
    group.remove(moderator)
    Chat::Message.with_deleted.where(chat_channel_id: channel.id).where.not(deleted_at: nil).each(&:recover!)
    get path
    expect(response.parsed_body["channels"]).to be_empty
  end

  it "opens a channel from the picker and removes it after the last native restore" do
    sign_in(moderator)
    Fabricate(:chat_message, chat_channel: channel)
    other = Fabricate(:chat_message)
    other.trash!(moderator)
    picker = "/mobile_sso/deleted-message-channels.json"
    get picker
    expect(response.status).to eq(200)
    selected = response.parsed_body.fetch("channels").find { |row| row["id"] == channel.id }
    channel_id = selected.fetch("id")
    get "/mobile_sso/channels/#{channel_id}/deleted-messages.json"
    expect(response.status).to eq(200)
    expect(response.parsed_body["messages"]).to contain_exactly(
      include(
        "id" => message.id,
        "can_restore" => true,
        "excerpt" => "Test removal"
      )
    )
    message_id = response.parsed_body.fetch("messages").sole.fetch("id")
    put "/chat/api/channels/#{channel_id}/messages/#{message_id}/restore", as: :json
    expect(response.status).to eq(200)
    get path_for(channel)
    expect(response.parsed_body["messages"]).to be_empty
    get picker
    expect(response.parsed_body.fetch("channels").pluck("id")).to eq([other.chat_channel_id])
  end

  it "excludes direct messages even for admins" do
    sign_in(Fabricate(:admin))
    get path_for(Fabricate(:direct_message_channel))
    expect(response.status).to eq(403)
  end

  it "paginates by deletion time and id" do
    sign_in(moderator)
    stub_const(described_class, "PAGE_SIZE", 1) do
      newer = Fabricate(:chat_message, chat_channel: channel)
      newer.trash!(moderator)
      get path_for(channel)
      expect(response.parsed_body["next_id"]).to eq(newer.id)
      get path_for(channel), params: { before_id: newer.id }
      expect(response.parsed_body["messages"].pluck("id")).to eq([message.id])
      expect(response.parsed_body["next_id"]).to be_nil
    end
  end
end

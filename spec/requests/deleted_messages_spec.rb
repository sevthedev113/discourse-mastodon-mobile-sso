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
    get path_for(channel)
    expect(response.status).to eq(403)
    sign_in(Fabricate(:user))
    get path_for(channel)
    expect(response.status).to eq(403)
  end

  it "lists only deleted chat in this category and drops restored messages" do
    sign_in(moderator)
    Fabricate(:chat_message, chat_channel: channel)
    Fabricate(:chat_message).trash!(moderator)
    get path_for(channel)
    expect(response.status).to eq(200)
    expect(response.parsed_body["messages"]).to contain_exactly(
      include(
        "id" => message.id,
        "can_restore" => true,
        "excerpt" => "Test removal"
      )
    )
    put "/chat/api/channels/#{channel.id}/messages/#{message.id}/restore.json"
    expect(response.status).to eq(200)
    get path_for(channel)
    expect(response.parsed_body["messages"]).to be_empty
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

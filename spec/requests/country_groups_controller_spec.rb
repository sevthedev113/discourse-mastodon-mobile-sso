# frozen_string_literal: true

RSpec.describe DiscourseMastodonMobileSso::CountryGroupsController do
  fab!(:user)
  fab!(:other_user, :user)
  fab!(:kenya, :chat_channel)
  fab!(:ghana, :chat_channel)
  fab!(:private_channel, :private_category_channel)

  let(:path) { "/mobile_sso/country-group.json" }

  before do
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone]
    SiteSetting.mastodon_mobile_country_groups =
      "KE:#{kenya.id}|GH:#{ghana.id}|MW:#{private_channel.id}"
  end

  describe "#show" do
    it "requires sign-in" do
      get path
      expect(response.status).to eq(403)
    end

    it "lists only eligible mapped country groups" do
      sign_in(user)
      get path
      expect(response.status).to eq(200)
      expect(
        response.parsed_body["groups"].pluck("country_code")
      ).to contain_exactly("KE", "GH")
      expect(response.parsed_body["selected_channel_id"]).to be_nil
    end

    it "hides a saved group if the member leaves it" do
      sign_in(user)
      put path,
          params: {
            user_id: user.id,
            channel_id: kenya.id,
            join: true
          },
          as: :json
      expect(response.parsed_body["selected_channel_id"]).to eq(kenya.id)
      kenya.remove(user)
      get path
      expect(response.parsed_body["selected_channel_id"]).to be_nil
    end
  end

  describe "#update" do
    it "can join and save a country group, then change it without leaving the old group" do
      sign_in(user)
      put path,
          params: {
            user_id: user.id,
            channel_id: kenya.id,
            join: true
          },
          as: :json
      expect(response.parsed_body["selected_channel_id"]).to eq(kenya.id)
      put path,
          params: {
            user_id: user.id,
            channel_id: ghana.id,
            join: true
          },
          as: :json
      expect(response.parsed_body["selected_channel_id"]).to eq(ghana.id)
      expect(kenya.membership_for(user)).to be_following
      get path
      expect(response.parsed_body["selected_channel_id"]).to eq(ghana.id)

      sign_in(other_user)
      get path
      expect(response.parsed_body["selected_channel_id"]).to be_nil
    end

    it "requires explicit consent to join an unjoined channel" do
      sign_in(user)
      put path,
          params: {
            user_id: user.id,
            channel_id: kenya.id,
            join: false
          },
          as: :json
      expect(response.status).to eq(403)
      expect(kenya.membership_for(user)).to be_nil
    end

    it "rejects inaccessible, unmapped and mismatched-account selections" do
      sign_in(user)
      unmapped = Fabricate(:chat_channel)
      [
        [user.id, private_channel.id],
        [user.id, unmapped.id],
        [other_user.id, kenya.id]
      ].each do |actor_id, channel_id|
        put path,
            params: {
              user_id: actor_id,
              channel_id: channel_id,
              join: true
            },
            as: :json
        expect(response.status).to eq(403)
      end
      get path
      expect(response.parsed_body["selected_channel_id"]).to be_nil
    end
  end
end

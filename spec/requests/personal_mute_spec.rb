# frozen_string_literal: true

RSpec.describe UsersController do
  describe "#notification_level" do
    fab!(:member) do
      Fabricate(:user, trust_level: 0, active: true, approved: true)
    end
    fab!(:target, :user)

    before { sign_in(member) }

    it "allows a regular member without an SSO link to mute at trust level zero" do
      put "/u/#{target.username}/notification_level.json",
          params: {
            notification_level: "mute"
          }
      expect(response.status).to eq(200)
      expect(MutedUser.exists?(user: member, muted_user: target)).to be(true)
    end

    it "does not give guests personal notification controls" do
      expect(Guardian.new.can_mute_users?).to be_falsey
    end

    context "with a linked Mastodon member" do
      before do
        Fabricate(
          :single_sign_on_record,
          user: member,
          external_id: "mastodon:109"
        )
      end

      it "exposes the preference and supports muting and unmuting at trust level zero" do
        get "/u/#{member.username}.json"
        expect(response.parsed_body.dig("user", "can_mute_users")).to eq(true)
        expect(response.parsed_body.dig("user", "ignored_usernames")).to eq([])

        put "/u/#{target.username}/notification_level.json",
            params: {
              notification_level: "mute"
            }
        expect(response.status).to eq(200)
        get "/u/#{member.username}.json"
        expect(
          response.parsed_body.dig("user", "muted_usernames")
        ).to contain_exactly(target.username)

        put "/u/#{target.username}/notification_level.json",
            params: {
              notification_level: "normal"
            }
        expect(response.status).to eq(200)
        expect(MutedUser.exists?(user: member, muted_user: target)).to be(false)
      end

      it "keeps staff, self and other accounts' preferences protected" do
        moderator = Fabricate(:moderator)
        [moderator, member].each do |protected_user|
          put "/u/#{protected_user.username}/notification_level.json",
              params: {
                notification_level: "mute"
              }
        end
        put "/u/#{target.username}/notification_level.json",
            params: {
              notification_level: "mute",
              acting_user_id: moderator.id
            }
        expect(MutedUser.where(user_id: [member.id, moderator.id])).to be_empty
      end
    end
  end
end

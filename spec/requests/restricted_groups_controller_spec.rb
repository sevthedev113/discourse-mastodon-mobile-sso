# frozen_string_literal: true

RSpec.describe DiscourseMastodonMobileSso::RestrictedGroupsController do
  fab!(:owner, :user)
  fab!(:applicant, :user)
  fab!(:reviewer, :user)
  fab!(:pilot, :group)
  fab!(:reviewers, :group)
  fab!(:other_group, :group)
  fab!(:other_reviewers, :group)

  let(:path) { "/mobile_sso/restricted-group.json" }
  let(:requests_path) do
    "/mobile_sso/restricted-group/#{pilot.id}/requests.json"
  end
  let(:reason) { "I would like to take part in the local mentoring programme." }

  before do
    pilot.add_owner(owner)
    pilot.update!(allow_membership_requests: true, full_name: "Mentoring group")
    reviewers.add(reviewer)
    SiteSetting.mastodon_mobile_restricted_group_id = pilot.id
    SiteSetting.mastodon_mobile_restricted_group_reviewers_id = reviewers.id
    SiteSetting.mastodon_mobile_restricted_group_access =
      "The private mentoring forum and chat."
  end

  it "lists both communities but scopes decisions to each assigned reviewer team" do
    other_group.add_owner(owner)
    other_group.update!(allow_membership_requests: true)
    SiteSetting.chat_enabled = true
    SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone].to_s
    applicant.update!(last_seen_at: 5.minutes.ago)
    applicant.user_option.update!(chat_enabled: true)
    channel = Fabricate(:private_category_channel, group: other_group, auto_join_users: true)
    manual_channel = Fabricate(:private_category_channel, group: other_group, auto_join_users: false)
    SiteSetting.mastodon_mobile_restricted_groups =
      [{ group_id: other_group.id, reviewers_id: other_reviewers.id, access: "Leadership chat." }].to_json
    other_requests = "/mobile_sso/restricted-group/#{other_group.id}/requests"
    sign_in(applicant)
    get path
    expect(response.parsed_body["groups"].pluck("status")).to eq(%w[available available])
    post "#{other_requests}.json", params: { membership_request_reason: reason }, as: :json
    expect(response.status).to eq(201)
    application = other_group.group_requests.find_by!(user: applicant)
    get path
    expect(response.parsed_body["groups"].pluck("status")).to eq(%w[available pending])
    expect(other_group.group_users.exists?(user: applicant)).to eq(false)
    expect(Chat::UserChatChannelMembership.exists?(chat_channel: channel, user: applicant)).to eq(false)

    sign_in(reviewer)
    get path
    expect(response.parsed_body["groups"].map { |row| row.values_at("id", "can_review") })
      .to eq([[pilot.id, true], [other_group.id, false]])
    get "#{other_requests}.json"
    expect(response.status).to eq(403)
    put "#{other_requests}/#{application.id}.json", params: { decision: "approve" }, as: :json
    expect(response.status).to eq(403)
    expect(other_group.users).not_to include(applicant)

    other_reviewers.add(reviewer)
    get "#{other_requests}.json"
    expect(response.parsed_body["requests"].pluck("id")).to eq([application.id])
    put "#{other_requests}/#{application.id}.json", params: { decision: "approve" }, as: :json
    expect(response.status).to eq(204)
    expect(other_group.group_users.exists?(user: applicant)).to eq(true)
    expect(pilot.users).not_to include(applicant)
    expect(other_group.group_requests.exists?(id: application.id)).to eq(false)
    expect(
      Chat::UserChatChannelMembership.find_by!(chat_channel: channel, user: applicant)
    ).to have_attributes(following: true, join_mode: "automatic")
    expect(Chat::UserChatChannelMembership.exists?(chat_channel: manual_channel, user: applicant)).to eq(false)

    sign_in(applicant)
    get path
    expect(response.parsed_body["groups"].map { |row| row.values_at("id", "status") })
      .to eq([[pilot.id, "available"], [other_group.id, "member"]])
  end

  describe "#show" do
    it "requires sign-in" do
      get path
      expect(response.status).to eq(403)
    end

    it "distinguishes an imported Mastodon placeholder from a custom chat avatar" do
      upload = Fabricate(:upload, origin: "https://example.com/avatars/original/missing.png")
      applicant.update!(uploaded_avatar: upload)
      serialized = -> { Chat::BasicUserSerializer.new(applicant, root: false).as_json }
      expect(serialized.call[:has_custom_avatar]).to eq(false)

      applicant.update!(uploaded_avatar: Fabricate(:upload))
      expect(serialized.call[:has_custom_avatar]).to eq(true)
    end

    it "shows the pilot and the access disclosure to non-members" do
      sign_in(applicant)
      get path
      expect(response.status).to eq(200)
      expect(response.headers["Cache-Control"]).to include("no-store")
      expect(response.parsed_body["group"]).to eq(
        "id" => pilot.id,
        "name" => "Mentoring group",
        "image_url" => nil,
        "access_scope" => "The private mentoring forum and chat.",
        "status" => "available",
        "channel_id" => nil,
        "can_review" => false
      )
    end

    it "gives members, and only members, the community's own open chat" do
      SiteSetting.chat_enabled = true
      SiteSetting.chat_allowed_groups = Group::AUTO_GROUPS[:everyone].to_s
      shared = Fabricate(:private_category_channel, group: pilot)
      shared.chatable.category_groups.create!(
        group: other_group,
        permission_type: CategoryGroup.permission_types[:full]
      )
      closed = Fabricate(:private_category_channel, group: pilot)
      closed.update!(status: :closed)
      own = Fabricate(:private_category_channel, group: pilot)

      sign_in(applicant)
      get path
      expect(response.parsed_body.dig("group", "channel_id")).to eq(nil)

      pilot.add(applicant)
      get path
      expect(response.parsed_body.dig("group", "channel_id")).to eq(own.id)

      SiteSetting.chat_enabled = false
      get path
      expect(response.parsed_body.dig("group", "channel_id")).to eq(nil)
    end

    it "returns the uploaded group image when one is configured" do
      pilot.update!(flair_upload: Fabricate(:upload))
      sign_in(applicant)
      get path
      expect(response.status).to eq(200)
      expect(response.parsed_body.dig("group", "image_url")).to eq(pilot.flair_url)
    end

    it "hides disabled, non-discoverable, automatic and privileged groups" do
      sign_in(reviewer)
      SiteSetting.mastodon_mobile_restricted_group_id = 0
      get path
      expect(response.parsed_body["group"]).to be_nil

      SiteSetting.mastodon_mobile_restricted_group_id =
        Group::AUTO_GROUPS[:staff]
      get path
      expect(response.parsed_body["group"]).to be_nil

      SiteSetting.mastodon_mobile_restricted_group_id = pilot.id
      pilot.update!(visibility_level: Group.visibility_levels[:owners])
      get path
      expect(response.parsed_body["group"]).to be_nil

      pilot.update!(
        visibility_level: Group.visibility_levels[:public],
        grant_trust_level: 2
      )
      get path
      expect(response.parsed_body["group"]).to be_nil
    end
  end

  describe "#create_request" do
    it "creates one native request and owner PM, then reports duplicate submissions" do
      sign_in(applicant)
      post requests_path,
           params: {
             membership_request_reason: " #{reason} "
           },
           as: :json
      expect(response.status).to eq(201)
      expect(request.filtered_parameters["membership_request_reason"]).to eq(
        "[FILTERED]"
      )
      expect(pilot.group_requests.find_by(user: applicant).reason).to eq(reason)
      expect(applicant.topics.last.allowed_users).to contain_exactly(
        applicant,
        owner
      )
      expect(pilot.users).not_to include(applicant)

      post requests_path,
           params: {
             membership_request_reason: reason
           },
           as: :json
      expect(response.status).to eq(409)
      expect(response.parsed_body["code"]).to eq("already_requested")
      get path
      expect(response.parsed_body["group"]["status"]).to eq("pending")
    end

    it "rejects non-pilot groups, invalid reasons, existing members and silenced applicants" do
      sign_in(applicant)
      post "/mobile_sso/restricted-group/#{other_group.id}/requests.json",
           params: {
             membership_request_reason: reason
           },
           as: :json
      expect(response.status).to eq(404)

      post requests_path, params: { membership_request_reason: " " }, as: :json
      expect(response.status).to eq(400)

      applicant.update!(silenced_till: 1.day.from_now)
      post requests_path,
           params: {
             membership_request_reason: reason
           },
           as: :json
      expect(response.status).to eq(403)
      expect(pilot.group_requests).to be_empty

      sign_in(owner)
      post requests_path,
           params: {
             membership_request_reason: reason
           },
           as: :json
      expect(response.status).to eq(403)
      expect(pilot.group_requests).to be_empty
    end
  end

  describe "#requests" do
    it "returns only this group's requests and limited fields to delegated reviewers" do
      request =
        GroupRequest.create!(group: pilot, user: applicant, reason: reason)
      GroupRequest.create!(group: other_group, user: applicant, reason: reason)
      GroupRequest.create!(group: pilot, user: reviewer, reason: reason)
      sign_in(owner)
      get requests_path
      expect(response.status).to eq(403)

      sign_in(reviewer)
      get requests_path
      expect(response.status).to eq(200)
      expect(response.headers["Cache-Control"]).to include("no-store")
      expect(response.parsed_body).to eq(
        "requests" => [
          {
            "id" => request.id,
            "username" => applicant.username,
            "reason" => reason
          }
        ],
        "next_id" => nil
      )

      reviewers.remove(reviewer)
      get requests_path
      expect(response.status).to eq(403)
      put "/mobile_sso/restricted-group/#{pilot.id}/requests/#{request.id}.json",
          params: {
            decision: "approve"
          },
          as: :json
      expect(response.status).to eq(403)
      expect(pilot.group_requests).to include(request)
      expect(pilot.users).not_to include(applicant)
    end
  end

  describe "#decide" do
    it "approves a pending request and records the real reviewer" do
      private_category = Fabricate(:private_category, group: pilot)
      other_category = Fabricate(:private_category, group: other_group)
      request =
        GroupRequest.create!(group: pilot, user: applicant, reason: reason)
      sign_in(applicant)
      get "/categories.json"
      expect(
        response.parsed_body.dig("category_list", "categories").pluck("id")
      ).not_to include(private_category.id, other_category.id)

      sign_in(reviewer)
      put "/mobile_sso/restricted-group/#{pilot.id}/requests/#{request.id}.json",
          params: {
            decision: "approve"
          },
          as: :json
      expect(response.status).to eq(204)
      expect(pilot.users).to include(applicant)
      expect(pilot.group_requests).to be_empty
      expect(pilot.group_histories.last).to have_attributes(
        acting_user: reviewer,
        target_user: applicant
      )
      expect(applicant.notifications.last.notification_type).to eq(
        Notification.types[:membership_request_accepted]
      )

      sign_in(applicant)
      get path
      expect(response.parsed_body["group"]["status"]).to eq("member")
      get "/categories.json"
      visible_ids =
        response.parsed_body.dig("category_list", "categories").pluck("id")
      expect(visible_ids).to include(private_category.id)
      expect(visible_ids).not_to include(other_category.id)
    end

    it "rejects a request and prevents a stale decision from approving its replacement" do
      request =
        GroupRequest.create!(group: pilot, user: applicant, reason: reason)
      decision_path =
        "/mobile_sso/restricted-group/#{pilot.id}/requests/#{request.id}.json"
      sign_in(reviewer)
      put decision_path, params: { decision: "reject" }, as: :json
      expect(response.status).to eq(204)
      audit =
        UserHistory.find_by!(
          custom_type: "mastodon_mobile_group_request_reject"
        )
      expect(audit.acting_user).to eq(reviewer)
      expect(audit.details).to include(
        "group_id: #{pilot.id}",
        "target_user_id: #{applicant.id}"
      )
      expect(audit.details).not_to include(reason)

      replacement =
        GroupRequest.create!(group: pilot, user: applicant, reason: reason)
      put decision_path, params: { decision: "approve" }, as: :json
      expect(response.status).to eq(409)
      expect(response.parsed_body["code"]).to eq("request_closed")
      expect(pilot.group_requests).to contain_exactly(replacement)
      expect(pilot.users).not_to include(applicant)
    end

    it "denies direct edits, cross-group requests, invalid decisions, and self approval" do
      request =
        GroupRequest.create!(group: pilot, user: applicant, reason: reason)
      outside =
        GroupRequest.create!(
          group: other_group,
          user: applicant,
          reason: reason
        )
      own = GroupRequest.create!(group: pilot, user: reviewer, reason: reason)
      sign_in(reviewer)
      put "/groups/#{pilot.id}/handle_membership_request.json",
          params: {
            user_id: applicant.id,
            accept: true
          },
          as: :json
      expect(response.status).to eq(403)

      put "/mobile_sso/restricted-group/#{pilot.id}/requests/#{outside.id}.json",
          params: {
            decision: "approve"
          },
          as: :json
      expect(response.status).to eq(409)

      put "/mobile_sso/restricted-group/#{pilot.id}/requests/#{request.id}.json",
          params: {
            decision: "false"
          },
          as: :json
      expect(response.status).to eq(400)

      put "/mobile_sso/restricted-group/#{pilot.id}/requests/#{own.id}.json",
          params: {
            decision: "approve"
          },
          as: :json
      expect(response.status).to eq(403)
      expect(pilot.group_requests).to contain_exactly(request, own)
      expect(pilot.users).to contain_exactly(owner)
    end
  end
end

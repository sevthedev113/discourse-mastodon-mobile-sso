# frozen_string_literal: true

module DiscourseMastodonMobileSso
  class RestrictedGroupMembership
    class RequestClosed < StandardError
    end

    def initialize(guardian)
      @guardian = guardian
    end

    def group(id = SiteSetting.mastodon_mobile_restricted_group_id)
      return if access_scope(id).blank?
      return if configs.values.any? { |config| config["reviewers_id"] == id }

      group = Group.find_by(id: id)
      unless closed_community_group?(group) && group.allow_membership_requests?
        return
      end
      unless group.visibility_level.in?(
               Group.visibility_levels.values_at(:public, :logged_on_users)
             )
        return
      end
      return unless @guardian.can_see_group?(group)
      unless group.group_users.exists?(owner: true) && reviewer_group(group)
        return
      end

      group
    end

    def groups
      configs.keys.filter_map { |id| group(id) }
    end

    def access_scope(id)
      configs[id]&.fetch("access")
    end

    def status(group)
      return "member" if group.group_users.exists?(user: @guardian.user)
      return "pending" if group.group_requests.exists?(user: @guardian.user)
      return "available" if eligible_user?(@guardian.user)

      "unavailable"
    end

    # Prefers the channel whose category is shared with the fewest other groups.
    def channel_id(group)
      return unless SiteSetting.chat_enabled

      Chat::CategoryChannel
        .where(
          status: :open,
          chatable_id:
            Category.where(
              id: group.category_groups.select(:category_id),
              read_restricted: true
            ).select(:id)
        )
        .includes(chatable: :category_groups)
        .select { |channel| @guardian.can_join_chat_channel?(channel) }
        .min_by { |channel| [channel.chatable.category_groups.size, channel.id] }
        &.id
    end

    def can_review?(group)
      return false unless eligible_user?(@guardian.user)
      return false if @guardian.can_edit_group?(group)

      reviewer_group(group)&.group_users&.exists?(user: @guardian.user) || false
    end

    def request(group, reason)
      group.with_lock do
        group = self.group(group.id)
        unless group && eligible_user?(@guardian.user)
          raise Discourse::InvalidAccess
        end

        GroupMembershipRequester.request(@guardian, group, reason)
      end
    end

    def decide(group, request_id, decision)
      group.with_lock do
        group = self.group(group.id)
        raise Discourse::InvalidAccess unless group && can_review?(group)

        request =
          group.group_requests.includes(:user).lock.find_by(id: request_id)
        raise RequestClosed unless request

        applicant = request.user
        raise Discourse::InvalidAccess if applicant == @guardian.user
        if decision == "approve" && !group.group_users.exists?(user: applicant)
          raise Discourse::InvalidAccess unless eligible_user?(applicant)

          group.add(applicant, notify: true)
          GroupActionLogger.new(@guardian.user, group).log_add_user_to_group(
            applicant
          )
        end

        StaffActionLogger.new(@guardian.user).log_custom(
          "mastodon_mobile_group_request_#{decision}",
          group_id: group.id,
          request_id: request.id,
          target_user_id: request.user_id
        )
        request.destroy!
      end
    end

    private

    def configs
      legacy = SiteSetting.mastodon_mobile_restricted_group_id
      base =
        if legacy.positive?
          {
            legacy => {
              "reviewers_id" => SiteSetting.mastodon_mobile_restricted_group_reviewers_id,
              "access" => SiteSetting.mastodon_mobile_restricted_group_access.strip,
            },
          }
        else
          {}
        end
      raw = SiteSetting.mastodon_mobile_restricted_groups
      return base if raw.blank?

      rows = JSON.parse(raw)
      unless rows.is_a?(Array) && rows.all? { |row| valid_config?(row) }
        raise ArgumentError, "Invalid private community configuration"
      end
      ids = rows.map { |row| row["group_id"] }
      if ids.uniq != ids || ids.include?(legacy)
        raise ArgumentError, "Duplicate private community group ID"
      end
      base.merge(rows.index_by { |row| row["group_id"] })
    rescue JSON::ParserError, ArgumentError => error
      Rails.logger.warn("[mobile_sso] Invalid mastodon_mobile_restricted_groups (#{error.class})")
      base
    end

    def valid_config?(row)
      row.is_a?(Hash) &&
        %w[group_id reviewers_id].all? { |key| row[key].is_a?(Integer) && row[key].positive? } &&
        row["access"].is_a?(String) && row["access"].strip.present? &&
        row["access"].length <= 500
    end

    def eligible_user?(user)
      user&.human? && user.active? &&
        (!SiteSetting.must_approve_users || user.approved?) &&
        !user.suspended? && !user.silenced?
    end

    def reviewer_group(group)
      reviewers =
        Group.find_by(
          id: configs[group.id]&.fetch("reviewers_id")
        )
      return if reviewers == group || !closed_community_group?(reviewers)
      return if reviewers.allow_membership_requests?

      reviewers
    end

    def closed_community_group?(group)
      group && !group.automatic? && !Group::AUTO_GROUP_IDS.key?(group.id) &&
        !group.public_admission? &&
        group.automatic_membership_email_domains.blank? &&
        group.grant_trust_level.nil? &&
        !group.group_associated_groups.exists? &&
        !group.category_moderation_groups.exists? &&
        !group.mcp_group_scopes.exists?
    end
  end
end

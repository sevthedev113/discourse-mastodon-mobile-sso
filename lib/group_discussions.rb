# frozen_string_literal: true

module DiscourseMastodonMobileSso
  module GroupDiscussionAccess
    # Bulk chat updates skip model callbacks. Never let a stale reader roster
    # grant access through a direct URL or a category listing before reconciliation.
    def secure_category_ids
      ids = super
      if ids.empty? || is_admin? ||
           SiteSetting.mastodon_mobile_group_discussions.blank?
        return ids
      end

      @mobile_discussion_category_ids ||=
        begin
          channels =
            GroupDiscussions.mappings.to_h do |channel_id, _, category_id|
              [category_id, channel_id]
            end
          channels.slice!(*ids)
          if channels.empty?
            ids
          elsif !SiteSetting.chat_enabled || !can_chat?
            ids - channels.keys
          else
            followed =
              Chat::UserChatChannelMembership.where(
                user_id: user.id,
                following: true,
                chat_channel_id:
                  Chat::Channel
                    .where(id: channels.values, chatable_type: "Category")
                    .where.not(status: :archived)
                    .select(:id)
              ).pluck(:chat_channel_id)
            ids.reject do |id|
              channels.key?(id) && !followed.include?(channels[id])
            end
          end
        end
    end
  end

  class GroupDiscussions
    def self.mappings
      mappings = SiteSetting.mastodon_mobile_group_discussions.split("|")
      unless mappings.all?(/\A[1-9]\d{0,17}:[1-9]\d{0,17}:[1-9]\d{0,17}\z/)
        return []
      end

      entries = mappings.map { |entry| entry.split(":").map(&:to_i) }
      counts = (0..2).map { |index| entries.map { |entry| entry[index] }.tally }
      entries.select do |entry|
        entry.each_with_index.all? { |id, index| counts[index][id] == 1 }
      end
    end

    def self.target(channel_id)
      entry = mappings.find { |id, _, _| id == channel_id }
      return unless entry

      _, group_id, category_id = entry
      group =
        Group.find_by(id: group_id, automatic: false, public_admission: false)
      unless group && !group.allow_membership_requests? &&
               !group.grant_trust_level &&
               group.category_groups.pluck(:category_id) == [category_id]
        return
      end

      category =
        Category.find_by(
          id: category_id,
          read_restricted: true,
          parent_category_id: nil
        )
      unless category &&
               category.category_groups.pluck(:group_id, :permission_type) ==
                 [[group_id, CategoryGroup.permission_types[:full]]]
        return
      end

      [group, category]
    end

    def self.sync(channel_id, user_id: nil)
      return unless mappings.any? { |id, _, _| id == channel_id }

      group, category = target(channel_id)
      return unless group

      # Keep the reader roster change in the same transaction as a join or leave.
      group.with_lock do
        channel =
          Chat::Channel.find_by(id: channel_id, chatable_type: "Category")
        current = group.group_users
        current = current.where(user_id: user_id) if user_id
        follower_ids = []
        if SiteSetting.chat_enabled && channel && !channel.archived? &&
             channel.chatable_id != category.id
          followers =
            channel.user_chat_channel_memberships.where(following: true)
          followers = followers.where(user_id: user_id) if user_id
          User
            .real
            .where(active: true, staged: false, id: followers.select(:user_id))
            .find_each do |user|
              if user.guardian.can_join_chat_channel?(channel)
                follower_ids << user.id
              end
            end
        end
        existing = current.pluck(:user_id)
        group.bulk_remove(existing - follower_ids)
        group.bulk_add(follower_ids - existing)
      end
    end

    def self.sync_all
      mappings.each { |channel_id, _, _| sync(channel_id) }
    end

    def self.audience_name(category_id)
      entry = mappings.find { |_, _, id| id == category_id }
      return unless entry && target(entry.first)

      Chat::Channel.find_by(id: entry.first, chatable_type: "Category")&.title
    end

    def self.destination(channel, guardian)
      unless SiteSetting.chat_enabled && guardian.user &&
               channel&.chatable_type == "Category" && channel.open?
        return
      end

      group, category = target(channel.id)
      return unless group
      category_id = category.id
      return if category_id == channel.chatable_id
      unless guardian.can_join_chat_channel?(channel) &&
               channel.membership_for(guardian.user)&.following?
        return
      end

      return unless group&.group_users&.exists?(user_id: guardian.user.id)

      return unless guardian.can_see_category?(category)

      {
        category_id: category.id,
        category_name: category.name,
        group_id: group.id,
        group_name: group.full_name.presence || group.name,
        can_create: guardian.can_create_topic_on_category?(category),
        about_topic_id: category.topic_id
      }
    end
  end
end

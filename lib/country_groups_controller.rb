# frozen_string_literal: true

module DiscourseMastodonMobileSso
  class CountryGroupsController < ::ApplicationController
    PREFERENCE = "mastodon_mobile_country_group_id"

    requires_login
    before_action :ensure_chat_access

    def show
      memberships =
        Chat::ChannelMembershipManager
          .all_for_user(current_user)
          .where(chat_channel_id: country_channels.map(&:id))
          .index_by(&:chat_channel_id)
      saved_id = current_user.custom_fields[PREFERENCE].to_i
      groups =
        country_channels.map do |channel|
          {
            country_code: country_codes.fetch(channel.id),
            channel:
              Chat::ChannelSerializer.new(
                channel,
                root: false,
                scope: guardian,
                membership: memberships[channel.id]
              ).as_json
          }
        end

      response.headers["Cache-Control"] = "private, no-store"
      render json: {
               groups: groups,
               selected_channel_id:
                 (saved_id if memberships[saved_id]&.following?)
             }
    end

    def update
      unless params[:user_id].to_s == current_user.id.to_s
        raise Discourse::InvalidAccess
      end
      channel =
        country_channels.find do |item|
          item.id.to_s == params[:channel_id].to_s
        end
      raise Discourse::InvalidAccess unless channel

      current_user.with_lock do
        unless channel.membership_for(current_user)&.following?
          raise Discourse::InvalidAccess unless params[:join] == true
          guardian.ensure_can_join_chat_channel!(channel)
          channel.add(current_user)
        end
        current_user.custom_fields[PREFERENCE] = channel.id
        current_user.save_custom_fields
      end

      show
    end

    private

    def ensure_chat_access
      unless SiteSetting.chat_enabled && guardian.can_chat?
        raise Discourse::InvalidAccess
      end
    end

    def country_codes
      @country_codes ||=
        SiteSetting
          .mastodon_mobile_country_groups
          .split("|")
          .each_with_object({}) do |entry, codes|
            match = entry.strip.match(/\A([A-Z]{2}):([1-9][0-9]*)\z/)
            codes[match[2].to_i] = match[1] if match
          end
    end

    def country_channels
      @country_channels ||=
        Chat::Channel
          .where(
            id: country_codes.keys,
            chatable_type: "Category",
            status: :open
          )
          .includes(:chatable)
          .order(:name, :id)
          .select { |channel| guardian.can_join_chat_channel?(channel) }
    end
  end
end

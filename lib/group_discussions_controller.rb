# frozen_string_literal: true

module DiscourseMastodonMobileSso
  class GroupDiscussionsController < ::PostsController
    requires_login

    def create
      channel = Chat::Channel.find_by(id: request.path_parameters[:channel_id])
      destination = GroupDiscussions.destination(channel, guardian)
      unless destination && destination[:can_create] &&
               params[:group_id].to_s == destination[:group_id].to_s &&
               params[:category_id].to_s == destination[:category_id].to_s
        raise Discourse::InvalidAccess
      end

      @category_id = destination.fetch(:category_id)
      super
    end

    private

    # Keep the native post validation and moderation pipeline, but never accept
    # an alternate destination, existing topic, or posting override from the client.
    def create_params
      super.slice(
        :raw,
        :title,
        :ip_address,
        :user_agent,
        :referrer,
        :writing_device
      ).merge(category: @category_id)
    end
  end
end

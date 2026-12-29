# frozen_string_literal: true

module DiscourseMastodonMobileSso
  class DeletedMessagesController < ::ApplicationController
    PAGE_SIZE = 25

    before_action :ensure_logged_in
    before_action :ensure_staff

    def index
      unless SiteSetting.chat_enabled && guardian.can_chat?
        raise Discourse::InvalidAccess
      end
      channel = Chat::Channel.find_by(id: params.require(:channel_id))
      unless channel&.category_channel? &&
               guardian.can_preview_chat_channel?(channel)
        raise Discourse::InvalidAccess
      end

      scope =
        Chat::Message
          .with_deleted
          .where(chat_channel_id: channel.id)
          .where.not(deleted_at: nil)
      if params[:before_id].present?
        cursor = scope.find_by(id: params[:before_id])
        raise Discourse::InvalidParameters unless cursor
        scope =
          scope.where("(deleted_at, id) < (?, ?)", cursor.deleted_at, cursor.id)
      end
      rows =
        scope
          .includes(:user, chat_channel: :chatable)
          .order(deleted_at: :desc, id: :desc)
          .limit(PAGE_SIZE + 1)
          .to_a
      can_write =
        guardian.can_post_in_chatable?(channel.chatable) ||
          guardian.can_moderate_chat?(channel.chatable)
      messages =
        rows
          .first(PAGE_SIZE)
          .filter_map do |message|
            next unless guardian.can_see_chat_message?(message)
            {
              id: message.id,
              username: message.user&.username,
              excerpt:
                message.build_excerpt(strip_links: true).to_s.truncate(240),
              deleted_at: message.deleted_at,
              can_restore:
                can_write &&
                  guardian.can_restore_chat?(message, channel.chatable)
            }
          end

      response.headers["Cache-Control"] = "private, no-store"
      render json: {
               messages: messages,
               next_id: rows.size > PAGE_SIZE ? rows[PAGE_SIZE - 1].id : nil
             }
    end
  end
end

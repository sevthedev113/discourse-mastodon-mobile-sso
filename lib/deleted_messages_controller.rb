# frozen_string_literal: true

module DiscourseMastodonMobileSso
  class DeletedMessagesController < ::ApplicationController
    PAGE_SIZE = 25

    before_action :ensure_logged_in
    before_action :ensure_staff
    before_action :authorize_chat

    def channels
      deleted = Chat::Message.with_deleted.where.not(deleted_at: nil)
      channels =
        Chat::Channel
          .where(
            id: deleted.select(:chat_channel_id),
            chatable_type: "Category",
            chatable_id: guardian.allowed_category_ids,
          )
          .includes(:chatable)
          .filter_map do |channel|
            next unless guardian.can_preview_chat_channel?(channel)
            { id: channel.id, title: channel.title(current_user) }
          end
      render json: { channels: channels.sort_by { |channel| [channel[:title].downcase, channel[:id]] } }
    end

    def index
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

      render json: {
               messages: messages,
               next_id: rows.size > PAGE_SIZE ? rows[PAGE_SIZE - 1].id : nil
             }
    end

    private

    def authorize_chat
      raise Discourse::InvalidAccess unless SiteSetting.chat_enabled && guardian.can_chat?
      response.headers["Cache-Control"] = "private, no-store"
    end
  end
end

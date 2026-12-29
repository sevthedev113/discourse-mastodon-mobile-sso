# frozen_string_literal: true

module DiscourseMastodonMobileSso
  class ChatReportsController < ::ApplicationController
    PAGE_SIZE = 20
    CHAT_ACTIONS = { agree_and_keep_message: :agree_and_keep_message, disagree: :disagree, ignore: :ignore }.freeze
    FORUM_ACTIONS = { agree_and_keep_message: :agree_and_keep, disagree: :disagree, ignore: :ignore_and_do_nothing }.freeze

    before_action :ensure_logged_in
    before_action :ensure_staff
    before_action :authorize_review

    def count
      render json: { count: reports.pending.count }
    end

    def index
      scope = reports.pending
      scope = scope.where("reviewables.id < ?", positive_id(:before_id)) if params.key?(:before_id)
      rows =
        scope
          .order(id: :desc)
          .limit(PAGE_SIZE + 1)
          .preload(:reviewable_scores, :topic, target: :user)
          .to_a
      ActiveRecord::Associations::Preloader.new(
        records: rows.grep(Chat::ReviewableMessage).map(&:target).compact,
        associations: { chat_channel: :chatable },
      ).call
      render json: {
               reviewables: rows.first(PAGE_SIZE).map { |row| summary(row) },
               next_id: rows.size > PAGE_SIZE ? rows[PAGE_SIZE - 1].id : nil,
             }
    end

    def show
      report = find_report
      raise Discourse::NotFound unless report.pending?
      render json: summary(report).merge(actions: decisions(report).keys)
    end

    def decide
      version = params.require(:version)
      raise Discourse::InvalidParameters unless version.is_a?(Integer) && version >= 0
      decision = params.require(:decision)
      Reviewable.transaction do
        report = find_report(lock: true)
        raise Reviewable::UpdateConflict unless report.pending? && report.version == version
        action = decisions(report).stringify_keys[decision]
        raise Discourse::InvalidAccess unless action
        result = report.perform(current_user, action, guardian: guardian, version: version)
        raise Discourse::InvalidParameters unless result.success?
      end
      render json: success_json
    rescue Reviewable::UpdateConflict
      head :conflict
    rescue Reviewable::InvalidAction
      raise Discourse::InvalidAccess
    end

    private

    def authorize_review
      response.headers["Cache-Control"] = "private, no-store"
      unless SiteSetting.mastodon_mobile_chat_review_enabled && SiteSetting.chat_enabled &&
               guardian.can_chat? && guardian.can_see_review_queue? && !current_user.silenced?
        raise Discourse::InvalidAccess
      end
    end

    def positive_id(key)
      value = params.require(key)
      raise Discourse::InvalidParameters unless value.to_s.match?(/\A[1-9]\d{0,18}\z/)
      value.to_i
    end

    # Chat flags need not carry category_id. Scope through the live target, not the payload.
    def reports
      visible = Reviewable.viewable_by(current_user, preload: false).reorder(nil)
      scope = Reviewable.where(id: visible.select(:id))
      if params.key?(:topic_id)
        raise Discourse::InvalidParameters if params.key?(:channel_id)
        return scope.where(id: forum_reports.select(:id), topic_id: positive_id(:topic_id))
      end

      channels =
        Chat::Channel.where(chatable_type: "Category", chatable_id: guardian.allowed_category_ids)
      channels = channels.where(id: positive_id(:channel_id)) if params.key?(:channel_id)
      chat = scope.where(
        type: Chat::ReviewableMessage.sti_name,
        target_type: Chat::Message.polymorphic_name,
        target_id: Chat::Message.where(chat_channel_id: channels.select(:id)).select(:id),
        topic_id: nil,
      )
      return chat if params.key?(:channel_id) || params[:include_forum] != "true"
      chat.or(scope.where(id: forum_reports.select(:id)))
    end

    def forum_reports
      topics = Topic.where(archetype: Archetype.default, category_id: guardian.allowed_category_ids)
      posts =
        guardian.reviewable_post_scope.where(
          deleted_at: nil,
          user_deleted: false,
          post_type: Post.types[:regular],
          topic_id: topics.select(:id),
        ).where("posts.topic_id = reviewables.topic_id")
      ReviewableFlaggedPost.where(target_type: "Post", target_id: posts.select(:id))
    end

    def find_report(lock: false)
      raise Discourse::InvalidParameters unless params.key?(:channel_id) || params.key?(:topic_id)
      report = reports.lock(lock).find(positive_id(:id))
      message = report.target
      message&.lock! if lock
      if report.is_a?(ReviewableFlaggedPost)
        message&.topic&.lock! if lock
        authorize_post(report)
        return report
      end
      raise Discourse::NotFound unless message && message.chat_channel_id == positive_id(:channel_id)
      authorize_message(message)
      report
    end

    def authorize_post(report)
      post = report.target
      topic = post&.topic
      unless topic && topic.id == report.topic_id && topic.archetype == Archetype.default &&
               !topic.trashed? && guardian.allowed_category_ids.include?(topic.category_id) &&
               post.post_type == Post.types[:regular] && !post.trashed? && !post.user_deleted? &&
               guardian.can_see_topic?(topic) && guardian.can_see_post?(post) &&
               guardian.can_review_post?(post)
        raise Discourse::InvalidAccess
      end
    end

    def authorize_message(message)
      channel = message&.chat_channel
      unless channel&.category_channel? && !message.trashed? &&
               guardian.can_see_chat_message?(message) &&
               guardian.can_moderate_chat?(channel.chatable)
        raise Discourse::InvalidAccess
      end
    end

    def decisions(report)
      return {} if report.potentially_illegal?
      if report.is_a?(ReviewableFlaggedPost)
        return {} if report.target.hidden? || report.author_silenced?
        actions = FORUM_ACTIONS
      else
        return {} if report.silenced_for_this_message?
        actions = CHAT_ACTIONS
      end
      native = report.actions_for(guardian)
      actions.select { |_, action| native.has?(action) }
    end

    def summary(report)
      message = report.target
      context =
        if report.is_a?(ReviewableFlaggedPost)
          authorize_post(report)
          {
            kind: message.is_first_post? ? "topic" : "reply",
            topic_id: message.topic_id,
            topic_title: message.topic.title,
            excerpt: message.excerpt(240, strip_links: true, strip_images: true).to_s.truncate(240),
          }
        else
          authorize_message(message)
          channel = message.chat_channel
          {
            channel_id: channel.id,
            channel_title: channel.title(current_user),
            excerpt: message.build_excerpt(strip_links: true).to_s.truncate(240),
          }
        end
      reasons =
        report.reviewable_scores.map do |score|
          case score.reviewable_score_type
          when ReviewableScore.types[:spam]
            "spam"
          when ReviewableScore.types[:inappropriate]
            "inappropriate"
          else
            "other"
          end
        end
      {
        id: report.id,
        version: report.version,
        author_username: message.user&.username,
        created_at: report.created_at,
        reasons: reasons.uniq,
      }.merge(context)
    end
  end
end

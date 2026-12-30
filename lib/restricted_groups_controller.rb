# frozen_string_literal: true

module DiscourseMastodonMobileSso
  class RestrictedGroupsController < ::ApplicationController
    PAGE_SIZE = 25

    requires_login
    before_action :prevent_caching

    rescue_from GroupMembershipRequester::AlreadyRequested do
      render json: { code: "already_requested" }, status: :conflict
    end
    rescue_from RestrictedGroupMembership::RequestClosed do
      render json: { code: "request_closed" }, status: :conflict
    end

    def show
      render json: {
               group: serialize_group(membership.group),
               groups: membership.groups.map { |group| serialize_group(group) },
             }
    end

    def create_request
      group = pilot_group
      reason = params.require(:membership_request_reason)
      unless reason.is_a?(String) && reason.strip.present? &&
               reason.strip.length <= GroupRequest::REASON_CHARACTER_LIMIT
        raise Discourse::InvalidParameters.new(:membership_request_reason)
      end

      membership.request(group, reason.strip)
      render json: { status: "pending" }, status: :created
    rescue ActiveRecord::RecordNotSaved
      render json: { code: "request_not_saved" }, status: :unprocessable_entity
    end

    def requests
      group = pilot_group
      raise Discourse::InvalidAccess unless membership.can_review?(group)

      scope =
        group.group_requests.joins(:user).where.not(user_id: current_user.id)
      scope =
        scope.where(
          "group_requests.id < ?",
          positive_id(:before_id)
        ) if params.key?(:before_id)
      rows = scope.includes(:user).order(id: :desc).limit(PAGE_SIZE + 1).to_a
      render json: {
               requests:
                 rows
                   .first(PAGE_SIZE)
                   .map do |request|
                     {
                       id: request.id,
                       username: request.user.username,
                       reason: request.reason
                     }
                   end,
               next_id: (rows[PAGE_SIZE - 1].id if rows.size > PAGE_SIZE)
             }
    end

    def decide
      group = pilot_group
      decision = params.require(:decision)
      unless decision.in?(%w[approve reject])
        raise Discourse::InvalidParameters.new(:decision)
      end

      membership.decide(group, positive_id(:request_id), decision)
      head :no_content
    end

    private

    def serialize_group(group)
      return unless group
      status = membership.status(group)
      {
        id: group.id,
        name: group.full_name.presence || group.name,
        image_url: (group.flair_url if group.flair_type == :image),
        access_scope: membership.access_scope(group.id),
        status: status,
        channel_id: (membership.channel_id(group) if status == "member"),
        can_review: membership.can_review?(group),
      }
    end

    def membership
      @membership ||= RestrictedGroupMembership.new(guardian)
    end

    def pilot_group
      membership.group(positive_id(:group_id)) || raise(Discourse::NotFound)
    end

    def positive_id(param)
      value = params.require(param).to_s
      unless value.match?(/\A[1-9][0-9]{0,18}\z/)
        raise Discourse::InvalidParameters.new(param)
      end
      value.to_i
    end

    def prevent_caching
      response.headers["Cache-Control"] = "private, no-store"
    end
  end
end

# frozen_string_literal: true

module Jobs
  class MobileGroupDiscussionMembershipSync < ::Jobs::Scheduled
    every 5.minutes

    def execute(_args)
      DiscourseMastodonMobileSso::GroupDiscussions.sync_all
    end
  end
end

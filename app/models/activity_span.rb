# A stretch of moving, exercising or sleeping, as a person's phone reported
# it (DAYBOOK.md). The daybook is put together from these and their trail.
class ActivitySpan < ApplicationRecord
  KINDS = %w[motion workout sleep].freeze
  MOTIONS = %w[walking running cycling driving].freeze

  belongs_to :principal
end

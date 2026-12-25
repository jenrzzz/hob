# A stretch of moving, exercising or sleeping, as a person's phone reported
# it, or a song or a game, as Last.fm and Steam did (DAYBOOK.md). The daybook is put together from these and their trail.
class ActivitySpan < ApplicationRecord
  REPORTED = %w[motion workout sleep].freeze # by a phone
  PLAYED = %w[music game].freeze
  KINDS = (REPORTED | PLAYED).freeze
  MOTIONS = %w[walking running cycling driving].freeze

  belongs_to :principal
end

# A stretch of moving, exercising or sleeping, as a person's phone reported
# it; a song or a game, as Last.fm and Steam did; an app in front on one of
# their computers, or a site visited there (DAYBOOK.md). The daybook is put together from these and their trail.
class ActivitySpan < ApplicationRecord
  REPORTED = %w[motion workout sleep].freeze # by a phone
  UNREPEATED = %w[music game computer browsing].freeze # deleted with the lines made of them
  KINDS = (REPORTED | UNREPEATED).freeze
  MOTIONS = %w[walking running cycling driving].freeze

  belongs_to :principal
end

# What a person has turned on (DAYBOOK.md). Nothing is, until they do.
class DaybookSetting < ApplicationRecord
  belongs_to :principal

  def as_json(*) = { "presence" => presence, "log" => log }
end

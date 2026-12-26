# What a person has turned on (DAYBOOK.md). Nothing is, until they do.
class DaybookSetting < ApplicationRecord
  belongs_to :principal

  def as_json(*)
    { "presence" => presence, "log" => log, "steam" => steam_name, "steam_available" => Steam.configured?,
      "lastfm" => lastfm_name, "lastfm_available" => Lastfm.configured?,
      "hidden_apps" => hidden_apps, "browsing" => browsing, "hidden_sites" => hidden_sites }
  end
end

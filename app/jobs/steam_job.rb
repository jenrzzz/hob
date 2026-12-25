# Asks Steam what everyone who linked an account is playing (DAYBOOK.md). At
# full clearance, as DaybookJob is. A miss is made up by the next.
class SteamJob < ApplicationJob
  queue_as :default

  def perform
    return unless Steam.configured?

    Clearance.with("intimate") do
      Current.set(surface: Daybook::SURFACE) do
        linked = DaybookSetting.where.not(steam_id: nil).where("log OR presence").includes(:principal).to_a
        return if linked.empty?

        playing = Steam.playing(linked.map(&:steam_id).uniq)
        linked.each { |setting| Daybook.played!(setting.principal, playing[setting.steam_id]) if playing.key?(setting.steam_id) }
      end
    end
  rescue Steam::Unavailable => e
    Rails.logger.warn("steam: #{e.message}")
  end
end

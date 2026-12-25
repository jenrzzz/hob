# Asks Last.fm what everyone who linked an account has listened to (DAYBOOK.md).
# At full clearance, as DaybookJob is. A miss is made up by the next.
class LastfmJob < ApplicationJob
  PAGES = 30 # a fortnight of listening all day, the first time

  queue_as :default

  def perform
    return unless Lastfm.configured?

    Clearance.with("intimate") do
      Current.set(surface: Daybook::SURFACE) do
        DaybookSetting.where.not(lastfm_name: nil).where("log OR presence").includes(:principal).to_a.each { |setting| catch_up(setting) }
      end
    end
  end

  private

  # Back until a page tells nothing new.
  def catch_up(setting)
    now = nil
    news = []
    (1..PAGES).each do |page|
      plays = Lastfm.plays(setting.lastfm_name, from: setting.lastfm_from, page: page)
      now ||= plays.find { |play| play.at.nil? }&.song
      heard = plays.select(&:at)
      fresh = heard - news - Daybook.heard(setting.principal, heard)
      news.concat(fresh)
      break if fresh.empty? || heard.size < Lastfm::PAGE
    end
    Daybook.listened!(setting.principal, news, now_playing: now, account: setting.lastfm_name)
  rescue Lastfm::Error => e
    Rails.logger.warn("lastfm: #{e.message}")
  end
end

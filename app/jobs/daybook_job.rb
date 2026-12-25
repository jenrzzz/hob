# Puts together what a person's phone just reported (DAYBOOK.md). At full
# clearance, since the trail is above the log it makes; what may come down
# is Daybook's to say.
class DaybookJob < ApplicationJob
  queue_as :default

  def perform(principal_id, since, surface)
    Clearance.with("intimate") do
      Current.set(surface: Daybook::SURFACE) do
        person = Principal.find_by(id: principal_id) or return
        DaybookSetting.transaction { Daybook.update!(person, since: since && Time.iso8601(since), surface: surface) }
      end
    end
  end
end

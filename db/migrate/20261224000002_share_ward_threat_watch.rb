# Every open threat used to get an exposure schedule of its own, so three
# threats ran the same scan three times in a row, every six hours. They share
# one now (Ward::Posture.watch): keep the oldest, point the threats and past
# missions at it, and drop the rest.
class ShareWardThreatWatch < ActiveRecord::Migration[8.1]
  def up
    # schedules and missions are realm-scoped, and RLS binds the owner too.
    Clearance.with("intimate") do
      ids = select_values("SELECT id FROM schedules WHERE created_by_id IS NULL AND name LIKE 'ward-threat-%' ORDER BY created_at, id")
      next if ids.empty?

      keep = connection.quote(ids.first)
      execute <<~SQL
        UPDATE schedules SET name = 'ward-threat-watch', payload = payload - 'threat', updated_at = now(),
                             description = 'the ward''s raised exposure cadence while a threat is open (THREATS.md)'
        WHERE id = #{keep}
      SQL
      rest = ids.drop(1).map { |id| connection.quote(id) }.join(", ")
      next if rest.empty?

      execute "UPDATE ward_threats SET schedule_id = #{keep} WHERE schedule_id IN (#{rest})"
      execute "UPDATE missions SET schedule_id = #{keep} WHERE schedule_id IN (#{rest})"
      execute "DELETE FROM schedules WHERE id IN (#{rest})"
    end
  end

  def down
    # The shared schedule serves the old code as it is.
  end
end

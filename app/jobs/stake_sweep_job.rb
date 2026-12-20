# Pays what has fallen due (INTENTIONS.md, "The stake"): queues a payment
# mission for each stake past its grace, and defaults the ones no form
# would take. Run by the clock (config/recurring.yml).
class StakeSweepJob < ApplicationJob
  def perform
    Clearance.with("intimate") { Intentions::Stakes.sweep! }
  end
end

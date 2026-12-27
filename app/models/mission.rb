# Work addressed to a principal that polls for it (SENTINEL.md): the passive
# queue / active worker protocol the GPU workers already use, generalized.
# An agent that can only make outbound connections leases the next mission,
# heartbeats while it works, and completes or fails it with a result. A
# lease that expires goes back to the queue.
class Mission < ApplicationRecord
  STATUSES = %w[queued leased completed failed cancelled].freeze
  DEFAULT_LEASE = 300 # seconds
  MAX_LEASE = 3600
  MAX_ATTACHMENTS = 5

  belongs_to :assignee, class_name: "Principal"
  belongs_to :created_by, class_name: "Principal", optional: true
  belongs_to :schedule, optional: true
  has_many :trajectories, class_name: "MissionTrajectory", dependent: :delete_all

  validates :title, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :realm, presence: true

  before_create { self.id ||= ULID.generate }
  # Tell the assignee on its own channel once the row is visible to a lease.
  after_create_commit :announce!

  scope :queued, -> { where(status: "queued") }
  scope :open, -> { where(status: %w[queued leased]) }
  scope :for, ->(principal) { where(assignee: principal) }

  def sentinel_request
    sentinel_request_id && SentinelRequest.find_by(id: sentinel_request_id)
  end

  # The petition whose build this mission is (SENTINEL.md, the forge).
  def petition
    Petition.find_by(mission_id: id)
  end

  # Lease the next queued mission for `principal`, highest priority first,
  # oldest first. Expired leases are requeued on the way in. Returns nil when
  # the queue is empty. SKIP LOCKED keeps two pollers from taking one mission.
  def self.lease_next!(principal, lease: DEFAULT_LEASE)
    lease = lease.to_i.clamp(1, MAX_LEASE)
    transaction do
      requeue_expired!(principal)
      candidate = queued.for(principal).order(priority: :desc, created_at: :asc).lock("FOR UPDATE SKIP LOCKED").first
      next nil unless candidate

      candidate.update!(status: "leased", lease_token: SecureRandom.hex(16), leased_at: Time.current,
                        lease_expires_at: lease.seconds.from_now, attempts: candidate.attempts + 1)
      candidate
    end
  end

  def self.requeue_expired!(principal = nil)
    scope = where(status: "leased").where(lease_expires_at: ...Time.current)
    scope = scope.for(principal) if principal
    scope.update_all(status: "queued", lease_token: nil, leased_at: nil, lease_expires_at: nil)
  end

  # Undo a lease that never reached its holder: back to the queue as if
  # it had not been taken.
  def release!
    update!(status: "queued", lease_token: nil, leased_at: nil, lease_expires_at: nil, attempts: [ attempts - 1, 0 ].max)
  end

  # Whether one of the mission's images is this digest.
  def attachment?(digest)
    Array(attachments).any? { |a| a["digest"] == digest.to_s }
  end

  def leased?
    status == "leased"
  end

  def settled?
    %w[completed failed cancelled].include?(status)
  end

  # The holder of the lease proves it with the token; a worker whose lease
  # expired and was re-leased elsewhere can no longer complete it.
  def held_by?(token)
    leased? && lease_token.present? && ActiveSupport::SecurityUtils.secure_compare(lease_token, token.to_s)
  end

  def heartbeat!(lease: DEFAULT_LEASE)
    update!(lease_expires_at: lease.to_i.clamp(1, MAX_LEASE).seconds.from_now)
  end

  def complete!(result)
    update!(status: "completed", result: result, lease_token: nil, error: nil)
    sentinel_request&.finish!(result)
    petition&.then { |p| Sentinel::Steward.built!(p, result) }
    report!((result.is_a?(Hash) && result["summary"].presence) || "done")
    PersonaLife::Wake.finished(self)
  end

  def fail!(message)
    update!(status: "failed", error: message.to_s.truncate(2000), lease_token: nil)
    sentinel_request&.fail!("mission #{id} failed: #{message}")
    petition&.then { |p| Sentinel::Steward.build_failed!(p, message) }
    report!(error)
    PersonaLife::Wake.finished(self)
  end

  def cancel!
    update!(status: "cancelled", lease_token: nil)
    sentinel_request&.fail!("mission #{id} was cancelled")
    petition&.then { |p| Sentinel::Steward.build_failed!(p, "build mission cancelled") }
  end

  private

  # "You have a mission": the nudge MUSE.md tells an agent to lease on.
  # Each assignee has its own channel, so skipsy does not wake for marley's.
  def announce!
    Notify.principal(assignee, title: "hob: mission for #{assignee.name}",
                     body: [ title, brief.presence, images_line, "POST /v1/missions/lease" ].compact.join("\n"), tags: "inbox_tray")
  end

  def images_line
    count = Array(attachments).size
    "#{count} #{count == 1 ? 'image' : 'images'} attached" if count.positive?
  end

  # The outcome, back to whoever queued it, on their channel; not when they
  # queued it for themselves. A mission nobody queued but one of hob's own
  # schedules (SCHEDULES.md) reports to the household: always when it
  # failed, and when it completed only if the worker asked (`notify: true`
  # in the result: an upkeep PR waiting for review, not one that merged).
  def report!(summary)
    if created_by.nil?
      return if schedule_id.nil? || (status == "completed" && !(result.is_a?(Hash) && result["notify"]))

      return Notify.person(title: "hob: #{assignee.name} #{status} #{title.truncate(60)}",
                           body: summary.to_s.truncate(300), tags: status == "completed" ? "eyes" : "warning")
    end
    return if created_by_id == assignee_id

    Notify.principal(created_by, title: "hob: #{assignee.name} #{status} #{title.truncate(60)}",
                     body: summary.to_s.truncate(300), tags: status == "completed" ? "white_check_mark" : "warning")
  end
end

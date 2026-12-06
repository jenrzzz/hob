module V1
  # The mission queue: work addressed to a principal that can only make
  # outbound connections, leased by polling.
  #
  # Pollers (agents and surface workers):
  #   POST /v1/missions/lease { wait?, lease? }  → 200 the mission (with lease_token), or
  #                                                200 { status: "empty" } when nothing is queued
  #   POST /v1/missions/:id/heartbeat { lease_token, lease? }
  #   POST /v1/missions/:id/complete  { lease_token, result }
  #   POST /v1/missions/:id/fail      { lease_token, error }
  #   POST /v1/missions/:id/trajectory { lease_token, archive }   (base64 of a Forge::Trajectory archive)
  #   GET  /v1/missions?status=        their own
  #   GET  /v1/missions/:id?wait=      (a creator waiting on a result may long-poll)
  #   GET  /v1/missions/:id/attachments/:digest   one of its images, the bytes themselves
  # People:
  #   POST /v1/missions { assignee, title, brief?, payload?, priority?, realm?, attachments? }
  #   POST /v1/missions/:id/cancel
  #
  # attachments: up to Mission::MAX_ATTACHMENTS image blocks, as a message's
  # content takes them ({ type: image, media_type, data: <base64> } or
  # { type: image, digest }), kept in Blob at the mission's realm. Without a
  # realm, a mission is queued at the lower of the caller's clearance and
  # the assignee's, so a photo shared from the phone reaches an agent that
  # cannot see everything its person can.
  class MissionsController < ApplicationController
    self.agent_actions = %i[index show lease heartbeat complete fail trajectory attachment]

    before_action :require_trusted!, only: %i[create cancel]

    def index
      rows = scope.order(created_at: :desc).limit(100)
      rows = rows.where(status: params[:status]) if params[:status].present?
      rows = rows.where(assignee: Principal.find_by!(name: params[:assignee])) if params[:assignee].present?
      render json: rows.map { |m| serialize(m) }
    end

    def show
      mission = scope.find(params[:id])
      long_poll(params[:wait]) { mission.reload.settled? } if params[:wait].present? && !mission.settled?
      render json: serialize(mission, token: mission.assignee_id == Current.principal.id)
    end

    def create
      assignee = Principal.find_by!(name: params.require(:assignee))
      realm = mission_realm(assignee)
      if Realm.rank_of(assignee.max_clearance) < Realm.rank_of(realm)
        raise Gateway::Invalid, "#{assignee.name} cannot see #{realm} missions"
      end

      mission = Mission.transaction do
        Mission.create!(
          assignee: assignee, created_by: Current.principal, title: params.require(:title), brief: params[:brief].presence,
          payload: hash_param(:payload) || {}, priority: params[:priority].to_i, realm: realm,
          attachments: attachments_param(realm)
        )
      end
      render json: serialize(mission), status: :created
    end

    # The bytes of one image the mission carries, for its assignee (or its
    # creator, or a trusted key) to look at or hand on. Only a digest the
    # mission names: this is not a way to read any blob by guessing.
    def attachment
      mission = scope.find(params[:id])
      raise ActiveRecord::RecordNotFound, "mission #{mission.id} carries no #{params[:digest]}" unless mission.attachment?(params[:digest])

      blob = Blob.find_by!(realm: mission.realm, digest: params[:digest])
      send_data blob.bytes, type: blob.media_type, disposition: "inline"
    end

    def lease
      mission = long_poll(params[:wait]) { Mission.lease_next!(Current.principal, lease: params[:lease].presence || Mission::DEFAULT_LEASE) }
      return render json: { status: "empty" } if mission.nil?
      # A worker that restarted mid-poll is not there to take it: put it back
      # rather than leave it held by no one until the lease runs out.
      if client_gone?
        mission.release!
        return head(:no_content)
      end

      render json: serialize(mission, token: true)
    end

    def heartbeat
      mission = held_mission
      mission.heartbeat!(lease: params[:lease].presence || Mission::DEFAULT_LEASE)
      render json: serialize(mission, token: true)
    end

    def complete
      mission = held_mission
      result = params[:result]
      result = result.permit!.to_h if result.respond_to?(:permit!)
      mission.complete!(result)
      render json: serialize(mission)
    end

    def fail
      mission = held_mission
      mission.fail!(params[:error].presence || "failed")
      render json: serialize(mission)
    end

    # What Claude Code did on the mission, kept beside it (SENTINEL.md,
    # "Trajectories"). Only while the lease holds, so before the report.
    def trajectory
      mission = held_mission
      rows = Trajectories.store!(mission, params.require(:archive).to_s.unpack1("m"))
      render json: { mission: mission.id, sessions: rows.size, lines: rows.sum(&:lines) }
    end

    def cancel
      mission = Mission.find(params[:id])
      raise Gateway::Invalid, "mission #{mission.id} is already #{mission.status}" if mission.settled?

      mission.cancel!
      render json: serialize(mission)
    end

    private

    def mission_realm(assignee)
      return requested_realm if params[:realm].present?

      [ Current.clearance, assignee.max_clearance ].min_by { |slug| Realm.rank_of(slug) }
    end

    def attachments_param(realm)
      blocks = Array(content_param(params[:attachments]))
      raise Gateway::Invalid, "at most #{Mission::MAX_ATTACHMENTS} attachments" if blocks.size > Mission::MAX_ATTACHMENTS

      blocks.map do |block|
        block = block.to_h.stringify_keys if block.respond_to?(:to_h)
        raise Gateway::Invalid, "attachments are image blocks: { type: image, media_type, data } or { type: image, digest }" unless block.is_a?(Hash) && block["type"] == "image"

        attachment = Attachments.image(block, realm: realm)
        # A digest held only below the mission's realm is copied up, so the
        # mission's own readers find its bytes where it lives.
        Blob.store!(bytes: Blob.fetch!(attachment["digest"]).bytes, media_type: attachment["media_type"], realm: realm) unless
          Blob.exists?(realm: realm, digest: attachment["digest"])
        attachment
      end
    end

    def scope
      Current.principal.trusted? ? Mission.all : Mission.where(assignee: Current.principal).or(Mission.where(created_by: Current.principal))
    end

    # Only the assignee holding the current lease may report on a mission.
    def held_mission
      mission = Mission.where(assignee: Current.principal).find(params[:id])
      raise Gateway::Invalid, "mission #{mission.id} is #{mission.status}" unless mission.leased?
      raise Gateway::Invalid, "lease_token does not hold mission #{mission.id}" unless mission.held_by?(params[:lease_token])

      mission
    end

    def serialize(mission, token: false)
      {
        id: mission.id, assignee: mission.assignee.name, created_by: mission.created_by&.name,
        title: mission.title, brief: mission.brief, payload: mission.payload, priority: mission.priority,
        realm: mission.realm, status: mission.status, attempts: mission.attempts,
        leased_at: mission.leased_at, lease_expires_at: mission.lease_expires_at,
        attachments: mission.attachments.presence&.map { |a| a.merge("href" => "/v1/missions/#{mission.id}/attachments/#{a['digest']}") },
        result: mission.result, error: mission.error, request: mission.sentinel_request_id, schedule: mission.schedule_id,
        created_at: mission.created_at, updated_at: mission.updated_at
      }.tap { |h| h[:lease_token] = mission.lease_token if token && mission.leased? }.compact
    end
  end
end

module Displays
  # A display, and a board, as a person reads them in the admin pages and
  # the companion app (DISPLAY.md, "People: admin and API"). What is on a
  # display is told only to a clearance at or above its realm, and is read
  # at the display's own realm, so it is what the device itself is given.
  module Report
    module_function

    # The grants that can release onto displays from above (SENTINEL.md,
    # "Releases"): read once for a page, and passed to `display` as `reach`.
    def reach
      SentinelPolicy.where.not(release: {}).includes(:principal).to_a
    end

    # One display. `detail` adds its rotation slot by slot, its live posts,
    # and the boards it could show.
    def display(display, clearance:, reach: self.reach, detail: false, at: Time.current)
      open = Displays.open_to?(display, clearance)
      row = { id: display.id, name: display.label, model: display.model, roles: display.roles, realm: display.realm,
              status: display.status, owner: display.owner&.name, audience: display.config["audience"].presence,
              released_to_by: reach.select { |rule| Realm.rank_of(rule.release["down_to"]) <= display.realm_rank }
                                   .map { |rule| { grant: rule.id, agent: rule.principal.name, capability: rule.capability } },
              width: display.width, height: display.height, rotate: display.rotate, palette: (display.palette unless display.browser?),
              palettes: display.palettes.presence, max_sleep: display.max_sleep,
              last_seen_at: display.last_seen_at&.iso8601, battery_mv: display.battery_mv, rssi: display.rssi,
              firmware: display.firmware, open: open }
      row[:next_wake_at] = Displays.next_wake_at(display, at: at).iso8601 if display.active?
      return row.compact unless open

      Clearance.with(display.realm) do
        showing = (Displays.now(display, at: at) if display.screen? || display.pending?)
        row[:showing] = showing_json(display, showing) if showing
        if detail
          row[:rotation] = rotation_json(display, showing, at) if display.screen?
          row[:posts] = display.posts.live(at).includes(:author).order(created_at: :desc).map(&:as_json)
          row[:boards] = DisplayBoard.includes(:owner).order(:name).map { |board| board_brief(board) } if display.screen?
        end
      end
      row.compact
    end

    # What is up: `kind` is the source's (board, post, clock, setup), `board`
    # the board's name when it is one, `post` the post's id when a post put
    # it there, `frame` the digest of the picture drawn for it, if any is.
    def showing_json(display, showing)
      kind, id = showing.source.split(":", 2)
      { title: showing.title, source: showing.source, kind: kind, board: (DisplayBoard.where(id: id).pick(:name) if kind == "board"),
        post: showing.post, remaining: showing.remaining.to_i, rotates: !showing.slot_left.nil?,
        frame: display.frames.where(source: showing.source).pick(:digest)&.delete_prefix("sha256:") }.compact
    end

    # Each slot as it is kept, and how it stands: `on` is the one up now,
    # `open` whether its window is, `missing` a board that is gone or above
    # the display's realm (and so skipped).
    def rotation_json(display, showing, at)
      boards = DisplayBoard.where(name: display.rotation.map { |slot| slot["board"] }).index_by(&:name)
      local = at.in_time_zone(Displays.zone)
      on = showing&.slot_left && showing.source
      display.rotation.map do |slot|
        board = boards[slot["board"]]
        slot.slice("board", "seconds", "when", "until", "by").symbolize_keys
            .merge(kind: board&.kind, missing: board.nil?, open: Rotation.open?(slot, local), on: !board.nil? && on == "board:#{board.id}")
            .compact
      end
    end

    def board_brief(board)
      { name: board.name, kind: board.kind, realm: board.realm, owner: board.owner&.name }
    end

    # A board, the rotations it is in, and the screens that could show it
    # (and so draw it: GET /v1/displays/:id/frame?board=).
    def board(board, screens: self.screens)
      board.as_json.merge(in_rotations: Displays.rotations_with(board), updated_at: board.updated_at&.iso8601,
                          screens: screens.select { |display| display.allows?(board.realm) }.map { |display| { id: display.id, name: display.label } })
    end

    def screens
      Display.active.where("'screen' = ANY(roles)").order(:name).to_a
    end
  end
end

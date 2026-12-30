# Displays (DISPLAY.md): the household's e-ink screens and readers. A screen
# shows one frame at a time, from its rotation unless a post interrupts it;
# a reader receives the post, an EPUB. Every device pulls; hob answers each
# wake with what to show and how long to sleep, and never pushes.
#
#   Displays.now(display)          → what a screen shows now, and for how long
#   Displays.wake(display)         → the frame to serve this wake, and the sleep after it
#   Displays.advance!(display)     → its rotation moves on to the next board
#   Displays.post!(...)            → a post on some displays, at the poster's clearance
#   Displays.adopt!(...)           → a pending TRMNL becomes a household display
#   Displays.show_board!(...)      → a person brings a board up on a screen for a while
#   Displays.define_board!(...)    → a board as a person defines it, of any kind
#   Displays.frame!(display)       → the frame of what a screen shows, for a person to look at
#
# Device routes look a display up by its token at the top clearance and do
# everything after at the display's own realm (Displays.as_device), the way
# a cast's feed does.
module Displays
  class Error < StandardError; end
  class NotFound < Error; end     # no such display, board or post (or not visible at this clearance)
  class Invalid < Error; end      # the caller's mistake
  class Forbidden < Error; end    # above the display's realm, or over the limit
  class Unavailable < Error; end  # limner could not draw it

  # `slot_left` is set only for a rotation's slot: the seconds to its next one.
  # `post` is the id of the post that put it up, when one did.
  Showing = Struct.new(:source, :title, :remaining, :slot_left, :post, keyword_init: true)
  Wake = Struct.new(:frame, :sleep, :source, keyword_init: true)

  SCREEN_TTL = 2.hours
  READER_TTL = 7.days
  MAX_TTL = 30.days
  ROTATE_SECONDS = 300       # a `rotate` post's slot
  POSTS_PER_HOUR = 20        # per author: a looping agent is not a strobe
  MAX_AGENT_BOARDS = 20      # widget boards an agent may keep
  MAX_AGENT_SLOTS = 10       # rotation slots an agent may hold on one display
  NOTICE = "A post goes up at the display's next wake, not now: `appears_by` says when. Anyone in the room can read a " \
           "screen, so nothing above a display's realm may go on it.".freeze

  # A panel's inks, as a person reads them.
  PALETTE_NAMES = { "bw" => "black and white", "grey4" => "4 greys", "grey16" => "16 greys", "bwry" => "black, white, red and yellow" }.freeze
  ROTATE_NAMES = { 0 => "as it left the box", 90 => "a quarter turn clockwise", 180 => "upside down", 270 => "a quarter turn anticlockwise" }.freeze

  module_function

  def zone
    ActiveSupport::TimeZone[ENV["HOB_TIME_ZONE"].to_s] || ActiveSupport::TimeZone["UTC"]
  end

  # The unit every frame is measured in, in the page's pixels: a thirtieth of
  # the short side, so a layout keeps its proportions from panel to panel. A
  # large page stops growing its type at 18 and has more of them instead: it
  # is read from across the kitchen, but it is there to hold more.
  def unit(width, height)
    [ [ width, height ].min / 30.0, 18.0 ].min
  end

  def top_realm
    Realm.order(rank: :desc).pick(:slug)
  end

  # Find a device by its token at the top clearance, then run the block at
  # the display's realm. Yields nil for no such token.
  def as_device(token)
    display = Clearance.with(top_realm) { Display.by_token(token) }
    return yield(nil) if display.nil?

    Clearance.with(display.realm) { yield display }
  end

  # What a screen shows at `at`. A pending display shows its setup screen;
  # the newest live interrupt post comes first; then the rotation, with any
  # `rotate` posts as slots at its end; an empty rotation is the clock.
  def now(display, at: Time.current)
    return Showing.new(source: "setup", title: "setup", remaining: display.max_sleep) if display.pending?

    posts = display.posts.screen.live(at).order(created_at: :desc).to_a
    boards = DisplayBoard.where(name: display.rotation.map { |slot| slot["board"] } + posts.filter_map(&:board_name)).index_by(&:name)
    shown = ->(name) { (board = boards[name]) && display.allows?(board.realm) ? board : nil }
    # A board post whose board is gone, or now above the display, stands down.
    posts.reject! { |p| p.board_name && !shown.(p.board_name) }

    if (post = posts.find { |p| p.priority == "interrupt" })
      source = post.board_name ? "board:#{boards[post.board_name].id}" : post.source
      return Showing.new(source: source, title: post.title, remaining: (post.until - at).ceil, post: post.id)
    end

    rotation = display.rotation.select { |slot| shown.(slot["board"]) }
    rotation += posts.select { |p| p.priority == "rotate" }.map { |p| { "board" => p.board_name || p.source, "seconds" => ROTATE_SECONDS } }
    slot = Rotation.at(rotation, at, shift: display.rotation_shift)
    return Showing.new(source: "clock", title: "clock", remaining: Rotation.until_edge(display.rotation, at.in_time_zone(zone))) unless slot

    if slot.board.start_with?("post:")
      post = posts.find { |p| p.source == slot.board }
      remaining = [ slot.remaining, (post.until - at).ceil ].min
      return Showing.new(source: slot.board, title: post.title, remaining: remaining, slot_left: slot.left, post: post.id)
    end

    board = boards[slot.board]
    Showing.new(source: "board:#{board.id}", title: board.name, remaining: slot.remaining, slot_left: slot.left)
  end

  # Someone at the screen asked for the next board: the rotation is shifted
  # so that slot starts now, runs its full time, and the rest follow it. An
  # interrupt post stays up, and the rotation behind it does not move. The
  # board after is drawn now, so asking again finds it ready.
  def advance!(display, at: Time.current)
    left = now(display, at: at).slot_left or return
    display.update_columns(rotation_shift: display.rotation_shift + left)
    DisplayRenderJob.perform_later(display.id, upcoming(display, at: at).last)
  end

  # The boards a screen could show, in rotation order then its live board
  # posts': what its browser view may open by name (DISPLAY.md, "In a
  # browser"). A board above the display's realm is never among them.
  def viewable_boards(display, at: Time.current)
    names = (display.rotation.map { |slot| slot["board"] } + display.posts.screen.live(at).filter_map(&:board_name)).uniq
    boards = DisplayBoard.where(name: names).index_by(&:name)
    names.filter_map { |name| boards[name] if boards[name] && display.allows?(boards[name].realm) }
  end

  # The frame to serve a waking screen, and how long it should sleep after.
  # The sleep ends when what it shows should change, or sooner for a post
  # that might arrive (max_sleep), never under a minute. When the frame for
  # now is not drawn yet, the newest frame there is stands in, and the
  # device comes back in a minute.
  def wake(display, at: Time.current)
    showing = now(display, at: at)
    frame = display.frames.find_by(source: showing.source)
    sleep = showing.remaining
    unless frame
      DisplayRenderJob.perform_later(display.id, showing.source)
      frame = display.frames.order(rendered_at: :desc).first
      sleep = Display::MIN_SLEEP
    end
    sleep = sleep.to_i.clamp(Display::MIN_SLEEP, display.max_sleep)
    frame&.update_columns(served_at: at)
    display.update_columns(last_sleep: sleep)
    Wake.new(frame: frame, sleep: sleep, source: showing.source)
  end

  # When a screen will next ask: its last sleep from when it was last seen,
  # or max_sleep from now when that is unknown.
  def next_wake_at(display, at: Time.current)
    return at + display.max_sleep unless display.last_seen_at

    expected = display.last_seen_at + (display.last_sleep || display.max_sleep)
    expected > at ? expected : at + Display::MIN_SLEEP
  end

  # The sources a screen will want soon: now, and what comes after it. The
  # sweep renders these ahead of the wake that asks for them.
  def upcoming(display, at: Time.current)
    first = now(display, at: at)
    after = now(display, at: at + first.remaining)
    [ first.source, after.source ].uniq
  end

  # Put something on displays. Each display gets its own row; a display
  # above the poster's clearance is fine, one below it is refused (anyone
  # in front of it could read what the poster has seen).
  def post!(displays:, author:, clearance:, role:, title:, content:, priority: "interrupt", ttl: nil, request_id: nil)
    raise Invalid, "name at least one display" if displays.empty?
    raise Invalid, "title is required" if title.blank?

    ttl = (ttl.presence || (role == "reader" ? READER_TTL : SCREEN_TTL)).to_i
    raise Invalid, "ttl is between 60 seconds and #{MAX_TTL.to_i / 86_400} days" unless ttl.between?(60, MAX_TTL.to_i)

    # The limit is for agents: a person at the admin page is not a loop.
    unless author.kind == "human"
      recent = Clearance.with(top_realm) { DisplayPost.where(author: author).where("created_at > ?", 1.hour.ago).count }
      raise Forbidden, "#{author.name} has posted #{recent} times this hour; the limit is #{POSTS_PER_HOUR}" if recent + displays.size > POSTS_PER_HOUR
    end

    displays.each do |display|
      raise Invalid, "#{display.label} is not active" unless display.active?
      raise Invalid, "#{display.label} is not a #{role}" unless display.roles.include?(role)
      unless display.allows?(clearance)
        raise Forbidden, "#{display.label} is a #{display.realm} display and this request is at #{clearance}: " \
                         "anyone in front of it could read what was posted. A person can post it, or raise the display's realm."
      end
    end

    content = content.deep_stringify_keys
    content = extract(content) if content["url"]
    board = board_for_post!(content["board"], displays, clearance) if content["board"]
    DisplayPost.transaction do
      displays.map do |display|
        display.posts.create!(author: author, realm: clearance, role: role, title: title, content: content,
                              priority: priority, until: Time.current + ttl, sentinel_request_id: request_id)
      end
    end.each { |post| DisplayRenderJob.perform_later(post.display_id, board ? "board:#{board.id}" : post.source) if role == "screen" }
  end

  # The board a post puts up: one the request may see, and every display may show.
  def board_for_post!(name, displays, clearance)
    board = DisplayBoard.find_by(name: name.to_s) or raise NotFound, "no board #{name} (display.boards has them)"
    raise Forbidden, "#{name} is #{board.realm}, above this request's clearance (#{clearance})" if Display.rank(board.realm) > Display.rank(clearance)

    displays.each do |display|
      raise Forbidden, "#{name} is #{board.realm}, above #{display.label}'s realm (#{display.realm})" unless display.allows?(board.realm)

      showable!(display, board)
    end
    board
  end

  # A person brings a board up on a screen for a while (the admin pages, the
  # app): an interrupt that names the board, stamped with the board's own
  # realm, since the board is all it carries. It replaces whichever board the
  # same person brought up before, so the last one asked for is the one up.
  def show_board!(display, board, by:, ttl: nil)
    raise Invalid, "#{display.label} is not an active screen" unless display.active? && display.screen?
    raise Forbidden, "#{board.name} is #{board.realm}, above #{display.label}'s realm (#{display.realm})" unless display.allows?(board.realm)

    display.posts.screen.live.where(author: by).select(&:board_name).each(&:clear!)
    post!(displays: [ display ], author: by, clearance: board.realm, role: "screen", title: board.name,
          content: { "board" => board.name }, ttl: ttl).first
  end

  # Whether a request at `clearance` may see what is on a display, and so
  # manage it: at or above its realm.
  def open_to?(display, clearance)
    (rank = Display.rank(clearance)) && rank >= display.realm_rank
  end

  # The display's own frame of what it shows now (or of one of its sources:
  # "board:<id>"), for a person to look at: drawn now if it has to be, at the
  # display's realm, as the device's wake reads it. When limner cannot draw,
  # or the board's data cannot be read, the frame on hand stands in. Displays::Png turns it upright.
  def frame!(display, source: nil, at: Time.current)
    Clearance.with(display.realm) do
      source ||= now(display, at: at).source
      Render.ensure!(display, source, now: at)
    rescue Unavailable, Calendars::Error, Todos::Error => e
      display.frames.find_by(source: source) or raise Unavailable, e.message
    end
  end

  # Live posts on a display taken down: the author's own, or all of them for
  # a person.
  def clear_posts!(display, by:)
    posts = display.posts.live.to_a
    posts.select! { |post| post.author_id == by.id } unless by.kind == "human"
    posts.each(&:clear!)
  end

  # A page for a reader: fetched the way http.get fetches (HTTP.md: the
  # public internet only), and cut to its readable part.
  def extract(content)
    answer = Web.get("url" => content["url"], "raw" => true, "max_chars" => Web::MAX_CHARS)
    raise Unavailable, "#{content['url']} answered #{answer['status']}" unless answer["ok"]
    raise Invalid, "#{content['url']} is not a page (#{answer['content_type']})" unless answer["body"]

    content.slice("url").merge("extracted" => Epub.readable(answer["body"]))
  rescue Web::Error => e
    raise Invalid, e.message
  end

  # A TRMNL a person matched by the code on its screen becomes theirs.
  def adopt!(friendly_id:, name:, owner:, realm: "household", rotation: nil)
    display = Display.find_by(friendly_id: friendly_id.to_s.upcase, status: "pending") or
      raise NotFound, "no pending display shows #{friendly_id}"
    display.update!(name: name, owner: owner, realm: realm, status: "active", rotation: rotation || display.rotation)
    display
  end

  # A page in a browser (HOME.md): nothing to adopt and nothing to hand a
  # device. Its owner, and anyone else who signs in, opens it at /home/<name>.
  def register_browser!(name:, owner:, realm: "personal")
    Display.create!(name: name, model: "browser", owner: owner, realm: realm, status: "active")
  end

  # A board only a browser can show stays off every other display.
  def showable!(display, board)
    return if display.browser? || !board.browser_only?

    raise Invalid, "#{board.name} is a #{board.config['view']} view, which only a browser display shows; #{display.label} is not one"
  end

  # A salver device, registered by hand: there is nothing to adopt, it only
  # needs the URL its card will hold.
  def register_salver!(name:, model:, owner:, realm: "household", roles: nil, rotate: nil, max_sleep: nil)
    spec = Display::MODELS[model] or raise Invalid, "unknown model #{model}"
    raise Invalid, "#{model} is not a salver device" unless spec["kind"] == "salver"

    attrs = { name: name, model: model, owner: owner, realm: realm, status: "active" }
    attrs[:roles] = roles if roles
    attrs[:max_sleep] = max_sleep if max_sleep
    if rotate
      attrs[:rotate] = rotate
      attrs[:width], attrs[:height] = spec["height"], spec["width"] if rotate % 180 != 0
    end
    Display.create!(attrs)
  end

  # How a device is set (the admin pages, the app): the way it hangs, the
  # inks it is drawn in, and the longest it sleeps. Only what is given
  # changes. Turning a screen a quarter swaps the page's sides. Its frames
  # were drawn for how it was, so they go, and what it shows now is drawn again.
  def configure!(display, rotate: nil, palette: nil, max_sleep: nil)
    raise Invalid, "#{display.label} is a page in a browser: it has no panel to set" if display.browser?

    attrs = {}
    unless rotate.nil?
      turn = Integer(rotate.to_s, exception: false)
      raise Invalid, "rotate is one of #{Display::ROTATIONS.join(', ')}" unless Display::ROTATIONS.include?(turn)

      attrs.merge!(rotate: turn, width: display.height, height: display.width) if (turn % 180) != (display.rotate % 180)
      attrs[:rotate] = turn
    end
    if palette.present?
      raise Invalid, "#{display.label} (#{display.model}) takes #{display.palettes.join(', ')}, not #{palette}" unless display.palettes.include?(palette.to_s)

      attrs[:depth] = Display::GREYS.key(palette.to_s) || 1
      attrs[:config] = display.config.merge("palette" => palette.to_s)
    end
    unless max_sleep.nil?
      seconds = Integer(max_sleep.to_s, exception: false)
      unless seconds&.between?(Display::MIN_SLEEP, Display::MAX_SLEEP)
        raise Invalid, "max_sleep is #{Display::MIN_SLEEP} to #{Display::MAX_SLEEP} seconds"
      end

      attrs[:max_sleep] = seconds
    end
    redraw = attrs.except(:max_sleep).any? { |key, value| display.public_send(key) != value }
    display.update!(attrs)
    if redraw
      display.frames.delete_all
      DisplayRenderJob.perform_later(display.id, now(display).source) if display.screen? || display.pending?
    end
    display
  rescue ActiveRecord::RecordInvalid => e
    raise Invalid, e.record.errors.full_messages.join("; ")
  end

  # Who can see a display, in its owner's words: told to whoever reads what
  # an agent would release onto it (SENTINEL.md, "Releases"). Blank clears it.
  MAX_AUDIENCE = 500

  def set_audience!(display, text)
    text = text.to_s.squish
    raise Invalid, "audience is at most #{MAX_AUDIENCE} characters" if text.length > MAX_AUDIENCE

    display.update!(config: display.config.merge("audience" => text.presence).compact)
    display
  end

  def set_rotation!(display, rotation)
    raise Invalid, "#{display.label} is not a screen: only a screen has a rotation" unless display.screen?

    rotation = rotation.map { |slot| slot.to_h.deep_stringify_keys }
    problems = Rotation.errors(rotation)
    raise Invalid, problems.join("; ") if problems.any?

    boards = DisplayBoard.where(name: rotation.map { |slot| slot["board"] }).index_by(&:name)
    rotation.each do |slot|
      board = boards[slot["board"]] or raise NotFound, "no board #{slot['board']}"
      raise Forbidden, "#{board.name} is #{board.realm}, above #{display.label}'s realm (#{display.realm})" unless display.allows?(board.realm)

      showable!(display, board)
    end
    display.update!(rotation: rotation)
    display
  end

  # A widget board an agent (or a person) makes or changes. It is the
  # author's, stamped with the clearance it was made at; a board someone
  # else owns is refused, and so is a board of another kind. Its owner may
  # put it again from below where it is kept: a put replaces the board
  # whole, so nothing of the old one comes down with it, and that is how a
  # board made too high to show anywhere is made again where it can be.
  def put_board!(name:, author:, clearance:, config:, stale_after: nil)
    board = Clearance.with(top_realm) { DisplayBoard.find_by(name: name) }
    if board
      raise Forbidden, "#{name} belongs to #{board.owner.name}; choose another name" unless board.owned_by?(author) || (author.kind == "human" && board.kind == "widgets")
      raise Invalid, "#{name} is a #{board.kind} board, not a widget board" unless board.kind == "widgets"
      unless board.owned_by?(author) || Display.rank(clearance) >= Display.rank(board.realm)
        raise Forbidden, "#{name} is #{board.realm}; change it at that clearance or above"
      end
    else
      mine = Clearance.with(top_realm) { DisplayBoard.where(owner: author).count }
      raise Forbidden, "#{author.name} has #{mine} boards; the limit is #{MAX_AGENT_BOARDS}. Delete one first." if author.kind == "agent" && mine >= MAX_AGENT_BOARDS

      board = DisplayBoard.new(name: name, kind: "widgets", owner: author)
    end
    board.assign_attributes(config: config, realm: clearance)
    board.stale_after = stale_after if stale_after
    # The row may be kept above this clearance until this save moves it.
    Clearance.with(top_realm) { board.save! }
    board
  rescue ActiveRecord::RecordInvalid => e
    raise Invalid, e.record.errors.full_messages.join("; ")
  end

  # A board as a person defines it (the admin pages, the app): any kind, at
  # a realm of their choosing no higher than they are working at. A board
  # that exists keeps its kind and its owner; what is left out stays as it
  # was. A config that came back without its picture bytes (as_json leaves
  # them out) keeps the pictures it had.
  def define_board!(name:, by:, clearance:, kind: nil, realm: nil, config: nil, stale_after: nil)
    board = DisplayBoard.find_by(name: name)
    if board.nil? && Clearance.with(top_realm) { DisplayBoard.exists?(name: name) }
      raise Forbidden, "a board named #{name} is kept above #{clearance}; choose another name"
    end

    raise Invalid, "a new board needs a kind (#{DisplayBoard::KINDS.join(', ')})" if board.nil? && kind.blank?

    board ||= DisplayBoard.new(name: name, kind: kind, owner: by, realm: realm.presence || clearance)
    raise Invalid, "#{name} is a #{board.kind} board; a board's kind does not change" if kind.present? && kind != board.kind

    if realm.present?
      raise Invalid, "#{realm} is not a realm" unless Display.rank(realm)
      raise Forbidden, "#{realm} is above this clearance (#{clearance})" if Display.rank(realm) > Display.rank(clearance)

      board.realm = realm
    end
    board.config = with_pictures(board, config.to_h.deep_stringify_keys) unless config.nil?
    board.stale_after = stale_after.to_i if stale_after.present?
    board.save!
    board
  rescue ActiveRecord::RecordInvalid => e
    raise Invalid, e.record.errors.full_messages.join("; ")
  end

  # `config` with the image bytes DisplayBoard#shown_config took out put back
  # from the board as it is kept.
  def with_pictures(board, config)
    config = config.except("bytes")
    case board.kind
    when "image"
      board.config.slice("data", "media_type").merge(config)
    when "widgets"
      return config unless config["widgets"].is_a?(Array)

      kept = Array(board.config["widgets"])
      widgets = config["widgets"].each_with_index.map do |widget, i|
        next widget unless widget.is_a?(Hash) && widget["type"] == "image" && widget["data"].blank? && kept[i].is_a?(Hash) && kept[i]["type"] == "image"

        kept[i].slice("data", "media_type").merge(widget.except("bytes"))
      end
      config.merge("widgets" => widgets)
    else config
    end
  end

  # A board gone, and out of every rotation it was in. Its owner's to delete,
  # or a person's.
  def delete_board!(board, by:)
    raise Forbidden, "#{board.name} belongs to #{board.owner.name}" unless board.owned_by?(by) || by.kind == "human"

    Clearance.with(top_realm) do
      Display.where("rotation @> ?", [ { board: board.name } ].to_json).find_each do |display|
        display.update!(rotation: display.rotation.reject { |slot| slot["board"] == board.name })
      end
      board.destroy!
    end
    board
  end

  # The displays a board is in, by name.
  def rotations_with(board)
    Clearance.with(top_realm) { Display.where("rotation @> ?", [ { board: board.name } ].to_json).pluck(:name) }
  end

  # A board into a screen's rotation, or a slot the same agent added before
  # changed. The slot remembers who added it: an agent takes out only its own
  # slots, and never a person's.
  def add_slot!(display, board, by:, clearance:, seconds: nil, window: nil, ends: nil)
    raise Invalid, "#{display.label} is not an active screen" unless display.active? && display.screen?
    unless display.allows?(clearance)
      raise Forbidden, "#{display.label} is a #{display.realm} display and this request is at #{clearance}: an agent changes only displays it may post to"
    end
    raise Forbidden, "#{board.name} is #{board.realm}, above #{display.label}'s realm (#{display.realm})" unless display.allows?(board.realm)

    showable!(display, board)
    slot = { "board" => board.name, "seconds" => (seconds || ROTATE_SECONDS).to_i, "by" => by.name }
    slot["when"] = window.to_h.stringify_keys if window.present?
    slot["until"] = ends.to_s if ends.present?
    rotation = display.rotation.map(&:dup)
    if (at = rotation.index { |s| s["board"] == board.name })
      existing = rotation[at]
      unless existing["by"] == by.name || by.kind == "human"
        raise Forbidden, "#{board.name} is already in #{display.label}'s rotation, put there by #{existing['by'] || 'a person'}"
      end
      rotation[at] = slot
    else
      mine = rotation.count { |s| s["by"] == by.name }
      raise Forbidden, "#{by.name} already has #{mine} slots on #{display.label}; the limit is #{MAX_AGENT_SLOTS}" if by.kind == "agent" && mine >= MAX_AGENT_SLOTS

      rotation << slot
    end
    problems = Rotation.errors(rotation)
    raise Invalid, problems.join("; ") if problems.any?

    display.update!(rotation: rotation)
    DisplayRenderJob.perform_later(display.id, "board:#{board.id}")
    slot
  end

  # A slot out of a screen's rotation: the agent's own, or any, for a person.
  def remove_slot!(display, board_name, by:)
    slot = display.rotation.find { |s| s["board"] == board_name } or raise NotFound, "#{board_name} is not in #{display.label}'s rotation"
    unless slot["by"] == by.name || by.kind == "human"
      raise Forbidden, "#{board_name} was put in #{display.label}'s rotation by #{slot['by'] || 'a person'}; only they can take it out"
    end

    display.update!(rotation: display.rotation.reject { |s| s["board"] == board_name })
    slot
  end

  # DisplaySweepJob's work, display by display at each one's realm. One that
  # limner cannot draw is logged and the rest go on.
  def sweep!(at: Time.current)
    return unless Limner.configured?

    # A browser display is drawn by the browser that opens it (HOME.md).
    Display.live.where.not(kind: "browser").where("'screen' = ANY(roles) OR status = 'pending'").find_each do |display|
      Clearance.with(display.realm) do
        sources = upcoming(display, at: at)
        sources.each do |source|
          Render.ensure!(display, source, now: at)
        rescue Unavailable, NotFound, Invalid, Calendars::Error, Todos::Error => e
          Rails.logger.warn("[displays] #{display.label}: #{source}: #{e.message}")
        end
        display.frames.where("updated_at < ?", at - 1.day).where.not(source: sources).delete_all
      end
    end
  end
end

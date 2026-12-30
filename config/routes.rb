Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  # Admin pages (a person's browser session; the API below takes bearer keys).
  # POST, not DELETE: API-only Rails has no Rack::MethodOverride for forms.
  get "login", to: "sessions#new"
  match "auth/:provider/callback", to: "sessions#create", via: %i[get post]
  get "auth/failure", to: "sessions#failure"
  # The companion app signing in (clients/ios): a browser sheet, then a key.
  get "app/sign_in", to: "app_sign_ins#new"
  post "app/sign_in", to: "app_sign_ins#create"
  post "logout", to: "sessions#destroy"
  # The household's page in a browser (HOME.md): a browser display, for a
  # signed-in person. `key` is post:<id> or board:<name>.
  # On the home's own host (HOB_HOME_URL), the front door is the home.
  root to: redirect("/home"), constraints: ->(request) { SignIn.home_host?(request.host) }
  get "home", to: "home#index", as: :homes
  get "home/:name", to: "home#show", as: :home, constraints: { name: /[a-z0-9]+(?:[_-][a-z0-9]+)*/ }
  scope "home/:name", constraints: { name: /[a-z0-9]+(?:[_-][a-z0-9]+)*/ }, as: :home do
    get "panels", to: "home#panels"
    get "sealed/:key", to: "home#sealed", as: :sealed, format: false, constraints: { key: /(?:post|board):[A-Za-z0-9_-]+/ }
    post "todos/complete", to: "home#complete_todo", as: :complete_todo
    post "posts/:id/clear", to: "home#clear_post", as: :clear_post
    post "requests/:id/decide", to: "home#decide", as: :decide_request
  end
  namespace :admin do
    root "dashboard#index"
    resources :principals, only: %i[index create] do
      resources :keys, only: :create
    end
    post "principals/:id/unfreeze", to: "principals#unfreeze", as: :unfreeze_principal
    post "principals/:id/delete", to: "principals#delete", as: :delete_principal
    get "sentinel", to: "sentinel#index"
    get "sentinel/requests/:id", to: "sentinel#show_request", as: :sentinel_request
    get "sentinel/petitions/:id", to: "sentinel#show_petition", as: :sentinel_petition
    post "sentinel/requests/:id/decide", to: "sentinel#decide_request", as: :decide_sentinel_request
    post "sentinel/petitions/:id/decide", to: "sentinel#decide_petition", as: :decide_sentinel_petition
    post "sentinel/requests/:id/recall", to: "sentinel#recall_request", as: :recall_sentinel_request
    get "displays", to: "displays#index"
    get "displays/boards", to: "display_boards#index", as: :display_boards
    post "displays/boards", to: "display_boards#save"
    get "displays/boards/:name", to: "display_boards#show", as: :display_board
    post "displays/boards/:name/delete", to: "display_boards#delete", as: :delete_display_board
    get "displays/:id", to: "displays#show", as: :display
    get "displays/:id/frame", to: "displays#frame", as: :display_frame
    post "displays/:id", to: "displays#update", as: :update_display
    post "displays/:id/settings", to: "displays#configure", as: :display_settings
    post "displays/:id/rotation", to: "displays#rotation", as: :display_rotation
    post "displays/:id/next", to: "displays#advance", as: :display_next
    post "displays/:id/show", to: "displays#put_up", as: :display_show
    post "displays/:id/posts/:post_id/clear", to: "displays#clear_post", as: :clear_display_post
    get "grants", to: "grants#index"
    get "grants/:id", to: "grants#show", as: :grant
    post "grants/:id", to: "grants#update", as: :update_grant
    get "gofer_keys", to: "gofer_keys#new", as: :gofer_keys
    post "gofer_keys", to: "gofer_keys#update"
    get "herald_keys", to: "herald_keys#new", as: :herald_keys
    post "herald_keys", to: "herald_keys#update"
    get "forge", to: "forge#index"
    get "forge/:id", to: "forge#show", as: :forge_mission
    get "forge/:id/trajectories/:trajectory", to: "forge#raw", as: :forge_trajectory
    get "usage", to: "usage#index"
    get "usage/:id", to: "usage#show", as: :usage_event
    get "people", to: "people#index"
    get "people/:id", to: "people#show", as: :person
    get "records", to: "records#index"
    get "records/:name", to: "records#show", as: :records_collection, constraints: { name: %r{[^/]+} }
    post "records/:name/restore", to: "records#restore_collection", as: :restore_records_collection, constraints: { name: %r{[^/]+} }
    post "records/:name/purge", to: "records#purge_collection", as: :purge_records_collection, constraints: { name: %r{[^/]+} }
    post "records/r/:id/restore", to: "records#restore_record", as: :restore_record
    post "records/r/:id/purge", to: "records#purge_record", as: :purge_record
    get "metrics", to: "metrics#index"
    get "metrics/:name", to: "metrics#show", as: :metric, constraints: { name: %r{[^/]+} }
    # What agents made, for a person to read and answer (ARTIFACTS.md).
    get "artifacts", to: "artifacts#index"
    get "artifacts/:id", to: "artifacts#show", as: :artifact
    get "artifacts/:id/versions/:version/raw", to: "artifacts#raw", as: :artifact_raw, constraints: { version: /\d+/ }
    post "artifacts/:id/remarks", to: "artifacts#remark", as: :artifact_remarks
    post "artifacts/:id/remarks/:remark/resolve", to: "artifacts#resolve", as: :resolve_artifact_remark
    post "artifacts/:id/decide", to: "artifacts#decide", as: :decide_artifact
    post "artifacts/:id/retract", to: "artifacts#retract", as: :retract_artifact
    post "artifacts/:id/restore", to: "artifacts#restore", as: :restore_artifact
    post "artifacts/:id/purge", to: "artifacts#purge", as: :purge_artifact
    resources :keys, only: [] do
      member do
        post :rotate
        post :revoke
      end
    end
  end

  # A podcast app's way in (CASTS.md, "Listening"): the token is the key.
  get "casts/:token/feed.xml", to: "cast_feeds#show", as: :cast_feed, format: false
  get "casts/:token/episodes/:id.mp3", to: "cast_feeds#audio", as: :cast_audio, format: false

  # The household's e-ink displays (DISPLAY.md, "Devices"): a TRMNL's own
  # API, at the paths its firmware knows, a salver reader's, and a browser's
  # view of a screen as HTML. The token is the key.
  get "api/setup", to: "trmnl#setup", format: false
  get "api/display", to: "trmnl#current", format: false
  post "api/log", to: "trmnl#log", format: false
  get "displays/:token/frames/:name.:ext", to: "display_frames#show", as: :display_frame, format: false,
      constraints: { name: /blank|[0-9a-f]{64}/, ext: /bmp|png/ }
  get "displays/:token/live", to: "display_live#show", as: :display_live, format: false
  get "displays/:token/live/:board", to: "display_live#show", as: :display_live_board, format: false,
      constraints: { board: /[a-z0-9]+(?:[_-][a-z0-9]+)*/ }
  get "salver/:token/editions/latest.epub", to: "salver#edition", format: false
  get "salver/:token/editions/latest.bmp", to: "salver#frame", format: false
  get "salver/:token/opds", to: "salver#opds", format: false

  # The desk helper's installers and scripts (clients/desk).
  get "desk/:file", to: "desk#show", format: false, constraints: { file: /[A-Za-z]+\.[a-z0-9]+/ }

  # Miniflux's webhook: a new forecast discussion redraws the weather board
  # (DISPLAY.md, "The weather board"). Signed, not keyed.
  post "hooks/miniflux", to: "hooks/miniflux#create", format: false

  namespace :v1 do
    # Casts (CASTS.md): the shows hob produces, and their episodes.
    resources :casts, param: :slug, only: %i[index show create update] do
      resources :episodes, only: %i[index show create], controller: "cast_episodes" do
        post :retry, on: :member
      end
    end
    resources :completions, only: %i[create show]
    resources :app_sessions, only: :create
    # A fresh passkey raises the app's key for a few minutes.
    post "elevation", to: "elevations#create"
    post "plugins/announce", to: "plugin_announcements#create", as: :plugin_announcement
    # News from a surface for an agent (SENTINEL.md).
    post "plugins/messages", to: "plugin_messages#create", as: :plugin_messages
    resources :conversations, only: %i[index create show] do
      resources :branches, only: %i[index create update], param: :name
      resource :chat, only: :create, controller: "chats"
      resources :events, only: :create
      get "nodes/:hash/siblings", to: "nodes#siblings"
      get "nodes", to: "nodes#index"
      get "pictures/:digest", to: "pictures#show"
    end
    resources :personas, param: :key, only: %i[index show create update] do
      post :import, on: :collection
      # A persona's sheet (MEMORY.md): proposed revisions, applied by a person.
      get "sheet", to: "persona_sheets#show"
      get "sheet/revisions", to: "persona_sheets#revisions"
      post "sheet/revisions", to: "persona_sheets#propose"
      post "sheet/revisions/:id/apply", to: "persona_sheets#apply"
      post "sheet/revisions/:id/reject", to: "persona_sheets#reject"
      post "sheet/rollback", to: "persona_sheets#rollback"
      post "sheet/accrete", to: "persona_sheets#accrete"
      post "sheet/review", to: "persona_sheets#review"
      # Her life between conversations (PersonaLife): read, a chew from a
      # conversation, and a one-time import of a life kept elsewhere.
      get "life", to: "persona_lives#show"
      post "life/chew", to: "persona_lives#chew"
      post "life/import", to: "persona_lives#import"
      post "life/rooms", to: "persona_lives#open_room"
      delete "life/rooms/:id", to: "persona_lives#close_room"
      # A slip (Slip): given by a person, never shown to her.
      get "slip", to: "persona_slips#show"
      post "slip", to: "persona_slips#create"
      delete "slip", to: "persona_slips#destroy"
      put "slip/shelf", to: "persona_slips#keep"
      delete "slip/shelf/:name", to: "persona_slips#forget", constraints: { name: %r{[^/]+} }
    end
    # The memory plane (MEMORY.md): entities, observations, recall.
    scope "memory", controller: "memory", as: "memory" do
      get "entities", action: :entities
      post "entities", action: :create_entity
      get "entities/:id", action: :entity, constraints: { id: %r{[^/]+} }
      post "observations", action: :deposit
      get "observations/:id", action: :observation
      post "observations/:id/supersede", action: :supersede
      post "observations/:id/retire", action: :retire
      post "recall", action: :recall
      get "file", action: :file
    end
    resources :presets, param: :key, only: %i[index show create update destroy]
    resources :snapshots, only: :show
    get "models", to: "models#index"
    # hob's own IRC, for a person to read (IRC.md, "For people"); nobody speaks here.
    get "irc/channels", to: "irc#channels"
    get "irc/lines", to: "irc#lines"
    get "irc/seeds", to: "irc#seeds"
    post "irc/seeds", to: "irc#plant"
    resources :prices, only: %i[index show update destroy], param: :model, constraints: { model: /[^\/]+/ }
    get "usage", to: "usage#show"
    # Who holds hob's keys, and gofer's and herald's, for a person to manage.
    get "principals", to: "principals#index"
    post "principals", to: "principals#create"
    post "principals/:id/unfreeze", to: "principals#unfreeze"
    post "principals/:id/delete", to: "principals#delete"
    post "principals/:id/keys", to: "principals#mint"
    post "keys/:id/rotate", to: "principals#rotate"
    post "keys/:id/revoke", to: "principals#revoke"
    get "gofer_keys", to: "gofer_keys#index"
    get "gofer_keys/current", to: "gofer_keys#current"
    post "gofer_keys", to: "gofer_keys#update"
    get "herald_keys", to: "herald_keys#index"
    get "herald_keys/:backend", to: "herald_keys#show", constraints: { backend: %r{[^/]+} }
    post "herald_keys", to: "herald_keys#update"
    # The household's ledger and the forge's work, for a person to look through.
    get "usage/report", to: "usage_calls#report"
    get "usage/calls", to: "usage_calls#calls"
    get "usage/calls/:id", to: "usage_calls#show"
    get "forge", to: "forge#index"
    get "forge/:id", to: "forge#show"
    get "forge/:id/sessions/:session", to: "forge#steps"
    get "forge/:id/sessions/:session/raw", to: "forge#raw"
    get "dashboard", to: "dashboard#show"
    # Who the household knows and what its agents keep, for a person to read
    # (and restore, and purge); agents ask the sentinel.
    get "people", to: "people#index"
    get "people/loops", to: "people#loops"
    post "people/import", to: "people#import"
    patch "people/loops/:id", to: "people#revise"
    post "people/loops/:id/settle", to: "people#settle"
    post "people/loops/:id/dismiss", to: "people#dismiss"
    get "people/:id", to: "people#show", constraints: { id: %r{[^/]+} }
    scope "records", controller: "records" do
      get "/", action: :index
      post "r/:id/restore", action: :restore_record
      post "r/:id/purge", action: :purge_record
      get ":name", action: :show, constraints: { name: %r{[^/]+} }
      post ":name/restore", action: :restore_collection, constraints: { name: %r{[^/]+} }
      post ":name/purge", action: :purge_collection, constraints: { name: %r{[^/]+} }
    end
    # What agents made (ARTIFACTS.md), for a person's key: a file too big
    # to pass through a model goes up as a request body.
    get "artifacts", to: "artifacts#index"
    post "artifacts", to: "artifacts#create"
    get "artifacts/:id", to: "artifacts#show"
    post "artifacts/:id/versions", to: "artifacts#create"
    get "artifacts/:id/remarks", to: "artifacts#remarks"
    # Where artifacts.upload sends a file: the token is the whole of the secret.
    match "artifact_uploads/:token", to: "artifact_uploads#create", via: %i[post put]
    # What the household counts (METRICS.md), for a person's app to define and report.
    get "metrics", to: "metrics#index"
    post "metrics", to: "metrics#create"
    post "metrics/points", to: "metrics#record"
    # Where a person has been (LOCATIONS.md): their own phone writes it, and only they read it.
    get "locations", to: "locations#index"
    post "locations", to: "locations#create"
    delete "locations", to: "locations#destroy"
    # Their day, put together from it (DAYBOOK.md).
    get "daybook", to: "daybook#show"
    patch "daybook", to: "daybook#update"
    delete "daybook", to: "daybook#destroy"
    post "daybook/spans", to: "daybook#report"
    patch "daybook/entries/:id", to: "daybook#correct"
    delete "daybook/entries/:id", to: "daybook#remove"
    patch "daybook/places/:id", to: "daybook#name_place"
    # The computers that report to it (DAYBOOK.md, "Computers"); the last two are the computer's own.
    post "computers", to: "computers#create"
    delete "computers/:id", to: "computers#destroy"
    post "computers/pair", to: "computers#pair"
    post "computers/report", to: "computers#report"
    post "computers/browsing", to: "computers#browsing"
    # A signed-in person's present moment (SITUATION.md); agents ask the sentinel.
    resource :situation, only: %i[show create], controller: "situation" do
      post :end, action: :end_observation
    end
    # Phones running the companion app (clients/ios): where people are pinged.
    resources :devices, only: %i[index create destroy], param: :token do
      post :ping, on: :member
    end

    # Todos (TODOS.md). A todo's id is "<backend>:<native id>": colons, maybe dots.
    resources :todos, only: %i[index show create update destroy], constraints: { id: /[^\/]+/ } do
      member do
        post :complete
        post :reopen
        post :drop
      end
    end
    resources :todo_lists, only: :index
    resources :todo_backends, only: %i[index show create update destroy], param: :name, constraints: { name: /[^\/]+/ } do
      post :check, on: :member
    end

    # Browsing (BROWSE.md): the household's browsers, and sessions in them.
    resources :browsers, only: %i[index show create update destroy], param: :name, constraints: { name: /[^\/]+/ } do
      post :check, on: :member
    end
    resources :browse_sessions, only: %i[index show create destroy] do
      post :actions, on: :member, action: :act
    end

    # Consoles (KVM.md): the household's KVMs, and sessions on them. People
    # look and close here; agents use the console.* capabilities.
    resources :consoles, only: %i[index show], param: :name, constraints: { name: /[^\/]+/ } do
      post :check, on: :member
    end
    resources :console_sessions, only: %i[index show destroy]

    # The household's displays, for a person (DISPLAY.md): what each shows,
    # its rotation and posts, and the boards there are to show.
    resources :displays, only: %i[index show update] do
      member do
        get :frame
        put :rotation
        post :next, action: :advance
        post "show", action: :put_up, as: :show_board
        delete "posts/:post_id", action: :clear_post
      end
    end
    resources :display_boards, only: %i[index show update destroy], param: :name, constraints: { name: /[^\/]+/ }
    # The sentinel (SENTINEL.md): where external agents ask.
    namespace :sentinel do
      get "history", to: "history#index"
      resources :requests, only: %i[index show create] do
        post :decide, on: :member
        post :recall, on: :member
        get "media/:index", on: :member, action: :media, constraints: { index: /\d+/ }
      end
      resources :petitions, only: %i[index show create] do
        post :decide, on: :member
      end
      resources :capabilities, only: %i[index show create update destroy], param: :name, constraints: { name: /[^\/]+/ } do
        post :accept, on: :member
      end
      resources :policies, only: %i[index show create update destroy] do
        post :revise, on: :member
      end
      # The same MCP server for an agent's key (CLAUDE_CODE.md, "Agents"):
      # its tools are what policy grants it, and each call is a request.
      post "mcp", to: "mcp#create"
      match "mcp", to: "mcp#unsupported", via: %i[get delete]
    end
    # The ward (WARD.md): checks post reports; people read findings.
    namespace :ward do
      post "runs", action: :create_run
      get "runs", action: :runs
      get "runs/:id", action: :run
      get "status", action: :status
      post "checks/:slug/run", action: :run_check
      get "findings", action: :findings
      post "findings/ack", action: :ack_many
      get "findings/:id", action: :finding
      post "findings/:id/ack", action: :ack
      post "findings/:id/unack", action: :unack
      get "notes", action: :notes
      post "notes", action: :create_note
      # Threats (THREATS.md): people report and decide; the worker observes.
      get "threats", action: :threats
      post "threats", action: :create_threat
      get "threats/:id", action: :threat
      post "threats/:id/notes", action: :threat_note
      post "threats/:id/retriage", action: :threat_retriage
      post "threats/:id/accept_risk", action: :threat_accept_risk
      post "threats/:id/standdown", action: :threat_standdown
      post "threats/:id/await_upstream", action: :threat_await_upstream
      post "threats/:id/extend", action: :threat_extend
      post "threats/:id/gotchas/:index", action: :threat_gotcha
      post "threats/:id/proposals/:proposal/:decision", action: :threat_decide, constraints: { decision: /confirm|decline/ }
      get "assets", action: :assets
      post "assets/sync", action: :sync_assets
      patch "assets/:id", action: :declare_asset
      post "observations", action: :create_observation
    end
    # hob as an MCP server (CLAUDE_CODE.md): a person's assistant's tools.
    post "mcp", to: "mcp#create"
    match "mcp", to: "mcp#unsupported", via: %i[get delete]

    resources :missions, only: %i[index show create] do
      post :lease, on: :collection
      member do
        post :heartbeat
        post :complete
        post :fail
        post :trajectory
        post :cancel
        get "attachments/:digest", action: :attachment, as: :attachment, constraints: { digest: /sha256:[0-9a-f]{64}/ }
      end
    end
  end
end

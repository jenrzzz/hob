module Admin
  # What the household's agents made, for the people who read it
  # (ARTIFACTS.md): every artifact in sight, the ones waiting for review
  # first, and one artifact's page, where a person reads a version, pins
  # remarks and redlines to it, answers the agent, and ends the review.
  #
  # An artifact's bytes are an agent's words, and a web page among them is
  # an agent's program. `raw` is the only action that hands them out as
  # they are, and it does so sandboxed (CSP `sandbox`): an origin of its
  # own, with no cookies and no way to ask hob for anything, and nothing
  # loaded from the network.
  class ArtifactsController < BaseController
    LISTED = 200
    # A page runs its own inline scripts and styles, and reaches nothing.
    PAGE_POLICY = "sandbox allow-scripts; default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval'; " \
                  "style-src 'unsafe-inline'; img-src data: blob:; font-src data:; media-src data: blob:; " \
                  "form-action 'none'; base-uri 'none'".freeze
    # Everything else runs nothing: an SVG opened by itself is a document too.
    STILL_POLICY = "sandbox; default-src 'none'; style-src 'unsafe-inline'; img-src data:".freeze
    # Added to a page while it is being reviewed: tells the review page
    # around it what the reader selected, so a remark can quote it. It can
    # say nothing else, and what it says only fills in a form.
    SELECTION_REPORTER = <<~HTML.freeze
      <script>(function () {
        var timer;
        document.addEventListener("selectionchange", function () {
          clearTimeout(timer);
          timer = setTimeout(function () {
            var s = window.getSelection();
            if (!s || s.isCollapsed || !s.rangeCount || !document.body) return parent.postMessage({ hob: "selection", exact: "" }, "*");
            var r = s.getRangeAt(0), before = document.createRange(), after = document.createRange();
            before.selectNodeContents(document.body); before.setEnd(r.startContainer, r.startOffset);
            after.selectNodeContents(document.body); after.setStart(r.endContainer, r.endOffset);
            parent.postMessage({ hob: "selection", exact: s.toString().slice(0, #{Artifacts::QUOTE_LIMIT}),
                                 prefix: before.toString().slice(-200), suffix: after.toString().slice(0, 200) }, "*");
          }, 150);
        });
      })();</script>
    HTML

    before_action :find_artifact, except: :index
    rescue_from Artifacts::NotFound, ActiveRecord::RecordNotFound do
      render plain: "Not found", status: :not_found
    end

    def index
      @artifacts = Artifact.live.includes(:made_by, :reviewer).order(Arel.sql("status = 'review' DESC, updated_at DESC")).limit(LISTED)
      @open = ArtifactRemark.open.where(artifact_id: @artifacts.map(&:id)).group(:artifact_id).count
      @retracted = Artifact.retracted.includes(:made_by, :retracted_by).order(retracted_at: :desc).limit(50)
    end

    def show
      @version = Artifacts.version!(@artifact, params[:version])
      @versions = @artifact.versions.light.includes(:made_by).order(:version)
      @threads = @artifact.remarks.threads.includes(:author, :resolved_by, replies: :author).order(:seq)
      case @artifact.kind
      when "text"
        previous = @artifact.versions.find_by(version: @version.version - 1) if params[:diff].present?
        @diff = Artifacts::Diff.lines(previous.text, @version.text) if previous
        @diffing = previous.present?
      when "data"
        @table = Artifacts::Table.read(@version)
      end
    end

    # The version's bytes, as they are, sandboxed.
    def raw
      version = Artifacts.version!(@artifact, params[:version])
      page = version.media_type == "text/html"
      bytes = version.bytes
      bytes += SELECTION_REPORTER.b if page && params[:review].present?
      response.headers["Content-Security-Policy"] = page ? PAGE_POLICY : STILL_POLICY
      response.headers["X-Content-Type-Options"] = "nosniff"
      response.headers["Cache-Control"] = "private, no-store"
      send_data bytes, type: served_type(version), filename: version.filename.presence || "#{@artifact.id}-v#{version.version}",
                       disposition: params[:download].present? ? "attachment" : "inline"
    end

    def remark
      attrs = { "artifact" => @artifact.id, "body" => params[:body].to_s, "version" => params[:version].presence&.to_i,
                "reply_to" => params[:reply_to].presence, "anchor" => anchor_param,
                "suggestion" => (params[:suggestion].to_s if params[:redline].present?) }.compact
      made = Artifacts.remark(attrs, by: writer)["remark"]
      redirect_to back(anchor: "thread-#{made['reply_to'] || made['id']}")
    rescue Artifacts::Error, JSON::ParserError => e
      redirect_to back, alert: e.message
    end

    def resolve
      Artifacts.resolve({ "artifact" => @artifact.id, "remark" => params[:remark] }, by: writer, resolved: params[:reopen].blank?)
      redirect_to back(anchor: "thread-#{params[:remark]}")
    rescue Artifacts::Error => e
      redirect_to back, alert: e.message
    end

    def decide
      Artifacts.decide({ "artifact" => @artifact.id, "verdict" => params[:verdict].to_s, "body" => params[:body].to_s }, by: writer)
      redirect_to back, notice: params[:verdict] == "accepted" ? "Accepted." : "Sent back for changes."
    rescue Artifacts::Error => e
      redirect_to back, alert: e.message
    end

    def retract
      Artifacts.retract!(@artifact, by: writer)
      redirect_to admin_artifacts_path, notice: "Took “#{@artifact.title}” away. It can be restored below, or purged."
    end

    def restore
      Artifacts.restore!(@artifact)
      redirect_to admin_artifact_path(@artifact), notice: "Restored."
    end

    def purge
      Artifacts.purge!(@artifact)
      redirect_to admin_artifacts_path, notice: "Purged “#{@artifact.title}”, its versions and its remarks, for good."
    rescue Artifacts::Error => e
      redirect_to admin_artifacts_path, alert: e.message
    end

    private

    # Retracted ones too: a person restores and purges from here.
    def find_artifact
      @artifact = Artifact.find(params[:id])
    end

    def writer
      Artifacts::Writer.new(principal: current_person, surface: "admin")
    end

    def anchor_param
      params[:anchor].present? ? JSON.parse(params[:anchor]) : nil
    end

    def back(anchor: nil)
      admin_artifact_path(@artifact, version: params[:version].presence, anchor: anchor)
    end

    # Text and data are handed out as plain text: only a page is a page.
    def served_type(version)
      case version.media_type
      when "text/html" then "text/html; charset=utf-8"
      when %r{\Aimage/} then version.media_type
      else "text/plain; charset=utf-8"
      end
    end
  end
end

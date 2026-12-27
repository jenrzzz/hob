module V1
  # What agents made (ARTIFACTS.md), for a person's key. The artifacts.*
  # tools carry an artifact as an argument, which sends every byte through
  # the model that calls them; a picture or a dataset of any size goes up
  # here instead, as the request's body, straight from the file. Agents
  # publish through the sentinel.
  #
  # GET  /v1/artifacts?status=&made_by=&for=&q=     the artifacts in sight (Artifacts.list)
  # GET  /v1/artifacts/:id?version=&content=false   one, and a version's text (Artifacts.get)
  # GET  /v1/artifacts/:id/remarks?since=&open=true what was said (Artifacts.remarks)
  # POST /v1/artifacts?title=&filename=&media_type=&note=&description=&for=&realm=
  # POST /v1/artifacts/:id/versions?note=&filename=&media_type=
  #      the body is the artifact's bytes, sent as application/octet-stream:
  #      what it is comes from media_type, or the filename's extension
  class ArtifactsController < ApplicationController
    UPLOAD_ATTRIBUTES = %w[title filename media_type note description for realm].freeze

    before_action :require_trusted!

    rescue_from(::Artifacts::Invalid) { |e| render json: { error: e.message }, status: :unprocessable_entity }
    rescue_from(::Artifacts::NotFound) { |e| render json: { error: e.message }, status: :not_found }

    def index
      filters = request.query_parameters.slice(*::Artifacts::LIST_FILTERS - %w[limit])
      render json: ::Artifacts.list(filters.merge("limit" => params[:limit].presence&.to_i).compact)
    end

    def show
      attrs = { "artifact" => params[:id], "version" => params[:version].presence, "content" => (false if params[:content] == "false") }
      render json: ::Artifacts.get(attrs.compact)
    end

    def remarks
      attrs = { "artifact" => params[:id], "since" => params[:since].presence, "open" => (true if params[:open] == "true"),
                "limit" => params[:limit].presence&.to_i }
      render json: ::Artifacts.remarks(attrs.compact)
    end

    def create
      attrs = request.query_parameters.slice(*UPLOAD_ATTRIBUTES).merge("artifact" => params[:id]).compact
      result = ::Artifacts.publish(attrs, by: ::Artifacts::Writer.new(principal: Current.principal, surface: Current.surface),
                                          bytes: request.body.read)
      render json: result, status: result["changed"] ? :created : :ok
    end
  end
end

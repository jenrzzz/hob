module V1
  # Where a file goes after artifacts.upload said it may (ARTIFACTS.md, "A
  # file too big to pass through a model"). There is no key: the token in
  # the path is the whole of the secret, was given to whoever asked through
  # the sentinel (or a person's own tools), and is good for one publish,
  # of what was asked for and nothing else, as whoever asked.
  #
  # POST /v1/artifact_uploads/:token     (PUT too: curl -T)
  #      the body is the artifact's bytes; answers as artifacts.publish does
  class ArtifactUploadsController < ApplicationController
    skip_before_action :authenticate!, :gate_agents!, :keep_dream_door
    skip_around_action :with_clearance

    rescue_from(::Artifacts::Invalid) { |e| render json: { error: e.message }, status: :unprocessable_entity }
    rescue_from(::Artifacts::NotFound) { |e| render json: { error: e.message }, status: :not_found }

    def create
      result = ::Artifacts.receive(params[:token]) { request.body.read }
      render json: result, status: result["changed"] ? :created : :ok
    end
  end
end

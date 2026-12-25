module V1
  # What the household's agents keep (RECORDS.md), for the people who decide
  # it, as /admin/records has it: every collection, live or retracted, and
  # the records taken away. Agents read and write through the sentinel.
  #
  # GET  /v1/records                      collections, and the latest retracted records
  # GET  /v1/records/:name                one collection, its latest records and its retracted ones
  # POST /v1/records/:name/restore
  # POST /v1/records/:name/purge { confirm_name }   for good; a fresh passkey
  # POST /v1/records/r/:id/restore { reason? }
  # POST /v1/records/r/:id/purge                    for good; a fresh passkey
  class RecordsController < ApplicationController
    LIMIT = 50

    before_action :require_trusted!
    before_action :require_elevated!, only: %i[purge_collection purge_record]

    rescue_from(::Records::Error) { |e| render json: { error: e.message }, status: :unprocessable_entity }

    def index
      counts = Record.live.group(:collection_id).count
      latest = Record.live.group(:collection_id).maximum(:updated_at)
      collections = RecordCollection.includes(:principal, :proposed_by, :retracted_by).order(:name)
      render json: { collections: collections.map { |c| collection_json(c, count: counts[c.id].to_i, last: latest[c.id]) },
                     retracted: retracted_json(Record.where.not(retracted_at: nil)) }
    end

    def show
      render_collection(RecordCollection.find_by!(name: params[:name]))
    end

    def restore_collection
      collection = RecordCollection.retracted.find_by!(name: params[:name])
      ::Records.restore_collection!(collection)
      render_collection(collection)
    end

    def purge_collection
      collection = RecordCollection.find_by!(name: params[:name])
      raise ::Records::Invalid, "type #{collection.name} to purge it" unless params[:confirm_name] == collection.name

      ::Records.purge_collection!(collection)
      Rails.logger.info("records: #{Current.principal.name} purged #{collection.name} from #{Current.surface}")
      head :no_content
    end

    def restore_record
      record = Record.find(params[:id])
      ::Records.restore!(record, by: ::Records::Writer.new(principal: Current.principal, surface: Current.surface), reason: params[:reason].presence)
      render json: record_json(record)
    end

    def purge_record
      record = Record.find(params[:id])
      ref = record.ref
      ::Records.purge!(record)
      Rails.logger.info("records: #{Current.principal.name} purged #{ref} from #{Current.surface}")
      head :no_content
    end

    private

    def render_collection(collection)
      live = collection.records.live
      latest = live.includes(:written_by).order(updated_at: :desc).limit(LIMIT)
      render json: collection_json(collection, count: live.count, last: live.maximum(:updated_at)).merge(
        schema: collection.schema, records: latest.map { |r| record_json(r) }, retracted: retracted_json(collection.records.where.not(retracted_at: nil))
      ).compact
    end

    def collection_json(collection, count:, last:)
      { name: collection.name, description: collection.description, realm: collection.realm, owner: collection.principal.name,
        proposed_by: collection.proposed_by&.name, key: collection.key_path, schema_version: collection.schema_version,
        has_schema: collection.schema.present?, count: count, last_write_at: last, retracted_at: collection.retracted_at,
        retracted_by: collection.retracted_by&.name }.compact
    end

    def record_json(record)
      { id: record.id, key: record.key, version: record.version, data: record.data, links: record.links,
        written_by: record.written_by.name, surface: record.surface, updated_at: record.updated_at }.compact
    end

    # Who took each away and why is on the version that did it.
    def retracted_json(scope)
      scope.includes(:collection).order(retracted_at: :desc).limit(LIMIT).map do |record|
        tombstone = record.versions.find_by(version: record.version)
        { id: record.id, ref: record.ref, collection: record.collection.name, retracted_at: record.retracted_at,
          by: tombstone&.principal&.name, reason: tombstone&.reason }.compact
      end
    end
  end
end

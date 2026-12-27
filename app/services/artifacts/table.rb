require "csv"

module Artifacts
  # A data artifact as rows and columns, for the page a person reviews it on
  # (ARTIFACTS.md, "Data"). CSV and TSV have a header row; JSON is a list of
  # objects, and NDJSON one object to a line. Rows are numbered from 1, the
  # header aside, which is what a cell anchor's `row` counts.
  module Table
    ROWS_SHOWN = 1000

    Read = Struct.new(:columns, :rows, :total, keyword_init: true) do
      def truncated? = total > rows.size
    end

    module_function

    # -> a Read, or nil when the bytes are not a table (JSON that is not a
    # list of objects, CSV that does not parse): the page shows the text.
    def read(version, limit: ROWS_SHOWN)
      text = version.text
      case version.media_type
      when "text/csv" then delimited(text, ",", limit)
      when "text/tab-separated-values" then delimited(text, "\t", limit)
      when "application/json" then objects(JSON.parse(text), limit)
      when "application/x-ndjson" then objects(text.each_line.map(&:strip).reject(&:empty?).map { |line| JSON.parse(line) }, limit)
      end
    rescue CSV::MalformedCSVError, JSON::ParserError
      nil
    end

    def delimited(text, separator, limit)
      rows = CSV.parse(text.delete_prefix("\uFEFF"), col_sep: separator, liberal_parsing: separator == "\t")
      header = rows.shift
      return nil if header.nil?

      columns = header.map.with_index { |name, i| name.presence || "column #{i + 1}" }
      Read.new(columns: columns, rows: rows.first(limit).map { |row| columns.each_index.map { |i| row[i] } }, total: rows.size)
    end

    def objects(list, limit)
      return nil unless list.is_a?(Array) && list.any? && list.all?(Hash)

      shown = list.first(limit)
      columns = shown.flat_map(&:keys).uniq
      Read.new(columns: columns, rows: shown.map { |object| columns.map { |column| cell(object[column]) } }, total: list.size)
    end

    def cell(value)
      value.is_a?(Hash) || value.is_a?(Array) ? value.to_json : value
    end
  end
end

module Displays
  # A chart widget (DISPLAY.md, "Widget boards"), drawn as inline SVG at
  # exactly its cell's size: black lines and bars on white, every value
  # written on the chart instead of read off an axis, which is what a small
  # 1-bit panel can show crisply. No network, no script.
  #
  #   { "type" => "chart", "title" => "Highs and lows", "unit" => "°",
  #     "labels" => %w[Mon Tue Wed],
  #     "series" => [ { "label" => "High", "values" => [ 58, 52, nil ] },
  #                   { "label" => "Low", "values" => [ 41, 36, 38 ] } ] }
  #
  # A series is a line unless it says "style": "bar". The first line is
  # solid with its values above it, the second dashed with its values below,
  # the third dotted. nil leaves a gap. Bars start from zero (or min).
  module Chart
    STYLES = %w[line bar].freeze
    MAX_LABELS = 14
    MAX_SERIES = 3
    DASHES = [ nil, "7 5", "2 4" ].freeze

    module_function

    def errors(widget, at)
      labels, series = widget["labels"], widget["series"]
      problems = []
      unless labels.is_a?(Array) && labels.size.between?(1, MAX_LABELS) && labels.all? { |l| l.is_a?(String) && l.length <= 12 }
        problems << "#{at} needs labels: 1 to #{MAX_LABELS} strings of at most 12 characters"
      end
      unless series.is_a?(Array) && series.size.between?(1, MAX_SERIES)
        return problems << "#{at} needs series: 1 to #{MAX_SERIES} of { label?, values, style? }"
      end

      series.each_with_index do |s, i|
        where = "#{at} series #{i + 1}"
        next problems << "#{where} must be an object with values" unless s.is_a?(Hash)

        unknown = s.keys - %w[label values style]
        problems << "#{where} has unknown keys #{unknown.join(', ')} (label, values, style)" if unknown.any?
        problems << "#{where} style is line or bar" if s.key?("style") && !STYLES.include?(s["style"])
        problems << "#{where} label is at most 20 characters" if s.key?("label") && !(s["label"].is_a?(String) && s["label"].length <= 20)
        values = s["values"]
        unless values.is_a?(Array) && values.all? { |v| v.nil? || v.is_a?(Numeric) } && values.any?(Numeric)
          problems << "#{where} values must be numbers (or null for a gap), at least one a number"
          next
        end
        problems << "#{where} has #{values.size} values for #{labels.size} labels" if labels.is_a?(Array) && values.size != labels.size
      end
      %w[min max].each { |key| problems << "#{at} #{key} must be a number" if widget.key?(key) && !widget[key].is_a?(Numeric) }
      problems
    end

    # -> an <svg> string, width × height pixels; u is the board's unit.
    def svg(widget, width, height, u)
      labels = widget["labels"]
      series = widget["series"].map { |s| s.merge("style" => s["style"] || "line") }
      lines = series.select { |s| s["style"] == "line" }
      bars = series.select { |s| s["style"] == "bar" }
      n = labels.size
      font = (0.8 * u).round
      slot = width / n.to_f

      values = series.flat_map { |s| s["values"] }.compact
      lo = [ widget["min"], values.min, (0 if bars.any?) ].compact.min.to_f
      hi = [ widget["max"], values.max ].compact.max.to_f
      if bars.empty? && widget["min"].nil? && widget["max"].nil?
        pad = [ (hi - lo) * 0.08, 1 ].max
        lo -= pad
        hi += pad
      end
      hi = lo + 1 if hi <= lo

      top = font + 4
      bottom = height - font - 6 - (lines.size > 1 ? font + 4 : 0)
      y = ->(v) { bottom - ((v - lo) / (hi - lo)) * (bottom - top) }
      x = ->(i) { (i + 0.5) * slot }
      show_values = slot >= 1.7 * u
      label = ->(v) { text = format_value(v); widget["unit"].to_s.length <= 1 ? "#{text}#{widget['unit']}" : text }

      out = []
      out << %(<svg xmlns="http://www.w3.org/2000/svg" width="#{width}" height="#{height}" viewBox="0 0 #{width} #{height}" ) +
             %(font-size="#{font}" font-weight="700" text-anchor="middle" style="display:block">)
      out << %(<line x1="0" x2="#{width}" y1="#{bottom.round(1)}" y2="#{bottom.round(1)}" stroke="#000" stroke-width="2"/>) if bars.any?

      bar_w = slot * 0.62 / [ bars.size, 1 ].max
      bars.each_with_index do |s, b|
        s["values"].each_with_index do |v, i|
          next if v.nil?

          left = x.(i) - slot * 0.31 + b * bar_w
          top_y = [ y.(v), bottom ].min
          h = (bottom - top_y).abs
          fill = b.zero? ? "#000" : "#fff"
          out << %(<rect x="#{left.round(1)}" y="#{top_y.round(1)}" width="#{(bar_w - 2).round(1)}" height="#{h.round(1)}" fill="#{fill}" stroke="#000" stroke-width="2"/>)
          out << %(<text x="#{(left + bar_w / 2 - 1).round(1)}" y="#{(top_y - 4).round(1)}">#{h(label.(v))}</text>) if show_values
        end
      end

      lines.each_with_index do |s, l|
        dash = DASHES[l] ? %( stroke-dasharray="#{DASHES[l]}") : ""
        width_px = l.zero? ? 3 : 2
        s["values"].each_with_index.chunk_while { |(a, _), (b, _)| !a.nil? && !b.nil? }.each do |run|
          points = run.reject { |v, _| v.nil? }
          next if points.size < 2

          path = points.map { |v, i| "#{x.(i).round(1)},#{y.(v).round(1)}" }.join(" ")
          out << %(<polyline points="#{path}" fill="none" stroke="#000" stroke-width="#{width_px}" stroke-linejoin="round"#{dash}/>)
        end
        s["values"].each_with_index do |v, i|
          next if v.nil?

          cx, cy = x.(i).round(1), y.(v).round(1)
          out << %(<circle cx="#{cx}" cy="#{cy}" r="#{l.zero? ? 4 : 3.5}" fill="#{l.zero? ? '#000' : '#fff'}" stroke="#000" stroke-width="2"/>)
          next unless show_values

          below = l.positive? && lines.size > 1
          ty = below ? cy + font + 4 : cy - 7
          out << %(<text x="#{cx}" y="#{ty.round(1)}" stroke="#fff" stroke-width="4" paint-order="stroke">#{h(label.(v))}</text>)
        end
      end

      labels.each_with_index do |text, i|
        out << %(<text x="#{x.(i).round(1)}" y="#{height - 3}" font-weight="800">#{h(text)}</text>)
      end
      out << "</svg>"
      out.join
    end

    def format_value(v)
      v.is_a?(Float) && v != v.round ? v.round(1).to_s : v.round.to_s
    end

    def h(text) = ERB::Util.html_escape(text)
  end
end

# One "bytes=a-b", "bytes=a-" or "bytes=-n" Range header, for the actions
# that hand out audio: a podcast app's episode, a worker's transcription.
module ByteRange
  extend ActiveSupport::Concern

  private

  # Anything else is the whole file. -> [first, last], [nil, nil], or [:unsatisfiable, nil]
  def byte_range(size)
    match = request.headers["Range"].to_s.match(/\Abytes=(\d*)-(\d*)\z/) or return [ nil, nil ]
    return [ nil, nil ] if match[1].empty? && match[2].empty?

    first, last = if match[1].empty?
      [ [ size - match[2].to_i, 0 ].max, size - 1 ]
    else
      [ match[1].to_i, match[2].empty? ? size - 1 : [ match[2].to_i, size - 1 ].min ]
    end
    first >= size || first > last ? [ :unsatisfiable, nil ] : [ first, last ]
  end
end

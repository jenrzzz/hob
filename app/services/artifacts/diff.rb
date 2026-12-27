module Artifacts
  # What changed between two versions of a text, a line at a time, for the
  # review page (ARTIFACTS.md, "Versions"). A longest common subsequence
  # over the lines the two do not share at either end.
  module Diff
    # Past this many differing lines on a side the table is too big to be
    # worth it, and the page says so.
    LIMIT = 1500

    module_function

    # -> [[:same | :del | :add, line]], or nil when the middle is over LIMIT.
    def lines(old, new)
      a, b = old.to_s.lines(chomp: true), new.to_s.lines(chomp: true)
      head = 0
      head += 1 while head < a.size && head < b.size && a[head] == b[head]
      tail = 0
      tail += 1 while tail < a.size - head && tail < b.size - head && a[-1 - tail] == b[-1 - tail]
      mid_a, mid_b = a[head, a.size - head - tail], b[head, b.size - head - tail]
      return nil if mid_a.size > LIMIT || mid_b.size > LIMIT

      a.first(head).map { |line| [ :same, line ] } + middle(mid_a, mid_b) + a.last(tail).map { |line| [ :same, line ] }
    end

    def middle(a, b)
      # lengths[i][j]: the longest common subsequence of a[i..] and b[j..].
      lengths = Array.new(a.size + 1) { Array.new(b.size + 1, 0) }
      (a.size - 1).downto(0) do |i|
        (b.size - 1).downto(0) do |j|
          lengths[i][j] = a[i] == b[j] ? lengths[i + 1][j + 1] + 1 : [ lengths[i + 1][j], lengths[i][j + 1] ].max
        end
      end

      out = []
      i = j = 0
      while i < a.size && j < b.size
        if a[i] == b[j]
          out << [ :same, a[i] ]
          i += 1
          j += 1
        elsif lengths[i + 1][j] >= lengths[i][j + 1]
          out << [ :del, a[i] ]
          i += 1
        else
          out << [ :add, b[j] ]
          j += 1
        end
      end
      out + a[i..].map { |line| [ :del, line ] } + b[j..].map { |line| [ :add, line ] }
    end
  end
end

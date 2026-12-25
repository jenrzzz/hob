module Daybook
  # A trail read as stays, trips, and gaps (DAYBOOK.md). Pure: fixes in,
  # segments out, oldest first and end to end.
  #
  # A stay is five minutes within a hundred metres. A phone that has settled
  # says so in its last fix (`still`) and then says nothing until it leaves,
  # so silence after one is staying. Any other long silence that ends far off
  # is a gap: hob cannot tell a dead battery from a flight.
  module Track
    RADIUS = 100
    STAY = 5.minutes
    SILENCE = 15.minutes
    # How far a phone can be from where it was still before it wakes.
    WAKES_WITHIN = 1000
    LEAST_TRIP = 150

    Segment = Struct.new(:kind, :from, :to, :latitude, :longitude, :distance, :speed, keyword_init: true)

    module_function

    def segments(fixes)
      out = []
      moving = []
      index = 0
      while index < fixes.size
        last, latitude, longitude = cluster(fixes, index)
        first = fixes[index]
        following = fixes[last + 1]
        lost = following && lost?(fixes[last], following)
        leaves = lost ? fixes[last].at : following&.at
        if fixes[index..last].any?(&:still) || (leaves || fixes[last].at) - first.at >= STAY
          trip!(out, moving + [ first ])
          out << Segment.new(kind: "stay", from: first.at, to: leaves, latitude: latitude, longitude: longitude)
          moving = lost ? [] : [ fixes[last] ]
          index = last + 1
        else
          moving << first
          lost = following && lost?(first, fixes[index + 1])
          index += 1
        end
        next unless lost

        trip!(out, moving)
        moving = []
        out << Segment.new(kind: "gap", from: fixes[index - 1].at, to: fixes[index].at)
      end
      trip!(out, moving, ongoing: true)
      out
    end

    # How far the fixes from `index` on stay together, and their middle.
    def cluster(fixes, index)
      latitude, longitude, count, last = fixes[index].latitude, fixes[index].longitude, 1, index
      while (fix = fixes[last + 1]) && metres(latitude, longitude, fix.latitude, fix.longitude) <= RADIUS + [ fix.accuracy, 50 ].min
        break if lost?(fixes[last], fix)

        count += 1
        latitude += (fix.latitude - latitude) / count
        longitude += (fix.longitude - longitude) / count
        last += 1
      end
      [ last, latitude, longitude ]
    end

    def lost?(one, other)
      !one.still && other.at - one.at > SILENCE && between(one, other) > WAKES_WITHIN
    end

    # From where one stay was left to where the next began. The first fix is
    # the last of the stay before, so the trip begins at the second.
    def trip!(out, fixes, ongoing: false)
      return if fixes.size < 2

      from = out.last&.to || fixes.first.at
      distance = fixes.each_cons(2).sum { |one, other| between(one, other) }
      return if distance < LEAST_TRIP || fixes.last.at <= from

      seconds = fixes.last.at - from
      out << Segment.new(kind: "trip", from: from, to: (fixes.last.at unless ongoing), distance: distance, speed: distance / seconds)
    end

    def between(one, other) = metres(one.latitude, one.longitude, other.latitude, other.longitude)

    def metres(lat1, lon1, lat2, lon2)
      rad = Math::PI / 180
      a = Math.sin((lat2 - lat1) * rad / 2)**2 +
          Math.cos(lat1 * rad) * Math.cos(lat2 * rad) * Math.sin((lon2 - lon1) * rad / 2)**2
      12_742_000 * Math.asin(Math.sqrt([ a, 1 ].min))
    end
  end
end

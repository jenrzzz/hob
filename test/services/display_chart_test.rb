require "test_helper"

# The chart widget (DISPLAY.md, "Widget boards"): validated like the rest,
# drawn as inline SVG with its values written on it.
class DisplayChartTest < ActiveSupport::TestCase
  CHART = { "type" => "chart", "title" => "Highs and lows", "unit" => "°", "labels" => %w[Mon Tue Wed],
            "series" => [ { "label" => "High", "values" => [ 52, 50, nil ] }, { "label" => "Low", "values" => [ 38, 35, 44 ] } ] }.freeze

  test "a good chart passes; the wrong shapes are named" do
    assert_empty Displays::Widgets.errors({ "widgets" => [ CHART ] })

    bad = CHART.merge("labels" => [ "Mon" ], "series" => [ { "values" => [ "hot" ], "style" => "pie", "color" => "red" } ], "min" => "0")
    problems = Displays::Widgets.errors({ "widgets" => [ bad ] }).join("; ")
    assert_includes problems, "unknown keys color"
    assert_includes problems, "style is line or bar"
    assert_includes problems, "values must be numbers"
    assert_includes problems, "min must be a number"
    assert_includes Displays::Widgets.errors({ "widgets" => [ CHART.merge("labels" => %w[Mon Tue]) ] }).join, "3 values for 2 labels"
  end

  test "lines and bars, every value written, a gap where a value is missing, text escaped" do
    svg = Displays::Chart.svg(CHART, 500, 100, 16)
    assert svg.start_with?("<svg"), svg
    assert_equal 2, svg.scan("<polyline").size
    assert_equal 5, svg.scan("<circle").size, "one line each; the high stops at its gap"
    assert_includes svg, 'stroke-dasharray="7 5"'
    %w[52° 50° 38° 35° 44° >Mon< >Wed<].each { |text| assert_includes svg, text }

    bars = Displays::Chart.svg({ "labels" => [ "<b>" ], "unit" => "%", "min" => 0, "max" => 100,
                                 "series" => [ { "style" => "bar", "values" => [ 70 ] } ] }, 60, 100, 16)
    assert_equal 1, bars.scan("<rect").size
    assert_includes bars, "70%"
    assert_includes bars, "&lt;b&gt;"
  end
end

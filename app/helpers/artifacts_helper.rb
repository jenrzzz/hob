# How the artifact pages say things (ARTIFACTS.md).
module ArtifactsHelper
  ARTIFACT_STATUS = { "review" => "waiting for review", "changes" => "changes asked for", "accepted" => "accepted" }.freeze
  # What Markdown may become: structure and emphasis. No images, so opening
  # a write-up fetches nothing from anywhere, and no attributes that could
  # carry script or style.
  MARKDOWN_TAGS = %w[p br hr h1 h2 h3 h4 h5 h6 strong em b i u s del ins sub sup code pre kbd samp blockquote ul ol li dl dt dd
                     a table thead tbody tfoot tr th td caption abbr span div].freeze
  MARKDOWN_ATTRIBUTES = %w[href title colspan rowspan start].freeze

  def artifact_status(artifact)
    ARTIFACT_STATUS.fetch(artifact.status)
  end

  # A text artifact as the page shows it: Markdown rendered and scrubbed,
  # anything else as it was written.
  def artifact_text(version)
    text = version.text
    return content_tag(:pre, text, class: "plain") unless version.media_type == "text/markdown"

    html = Kramdown::Document.new(text, input: "kramdown", auto_ids: false).to_html
    sanitize(html, tags: MARKDOWN_TAGS, attributes: MARKDOWN_ATTRIBUTES)
  end

  # Where a remark points when it is not at words, for the panel.
  def anchor_label(anchor)
    case anchor && anchor["type"]
    when "region" then "a region of the picture"
    when "cell" then [ ("row #{anchor['row']}" if anchor["row"]), anchor["column"] ].compact.join(" · ")
    end
  end

  def remark_author(remark)
    remark.author.trusted? ? remark.author.name : "#{remark.author.name} (agent)"
  end
end

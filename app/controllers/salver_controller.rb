# An Xteink running salver, pointed at hob (DISPLAY.md, "Xteink: hob is
# another salver server"). The firmware appends /editions/latest.{epub,bmp}
# to the URL on its card and sends If-None-Match; every answer says when to
# look again.
#
# GET /salver/:token/editions/latest.epub   the post: always 200 or 304 (a 404 would skip the frame)
# GET /salver/:token/editions/latest.bmp    a screen's frame; 404 for a reader alone
# GET /salver/:token/opds                   the post as an OPDS shelf, for a reader still pointed at feedcurator
class SalverController < DisplayDeviceController
  def edition
    as_display(params[:token]) do
      next render(json: { error: "not found" }, status: :not_found) unless @display.active? && @display.salver?

      @display.seen!
      epub = post_epub
      schedule!(@display.screen? ? Displays.wake(@display).sleep : @display.max_sleep)
      response.headers["X-Salver-Edition"] = epub.edition
      response.headers["X-Salver-Title"] = epub.title
      conditional(epub.digest) { send_data epub.bytes, type: "application/epub+zip", disposition: "inline", filename: "#{epub.edition}.epub" }
    end
  end

  def frame
    as_display(params[:token]) do
      next render(json: { error: "not found" }, status: :not_found) unless @display.active? && @display.salver? && @display.screen?

      wake = Displays.wake(@display)
      schedule!(wake.sleep)
      next render(json: { error: "nothing drawn yet" }, status: :not_found) unless wake.frame&.media_type == "image/bmp"

      conditional(wake.frame.hex) { send_data wake.frame.bytes, type: "image/bmp", disposition: "inline", filename: "latest.bmp" }
    end
  end

  def opds
    as_display(params[:token]) do
      next render(json: { error: "not found" }, status: :not_found) unless @display.active? && @display.reader?

      epub = post_epub
      base = "#{public_base}/salver/#{@display.token}"
      render xml: <<~XML, content_type: "application/atom+xml;profile=opds-catalog;kind=acquisition"
        <?xml version="1.0" encoding="UTF-8"?>
        <feed xmlns="http://www.w3.org/2005/Atom" xmlns:opds="http://opds-spec.org/2010/catalog">
          <id>urn:hob:display:#{@display.id}</id>
          <title>hob · #{ERB::Util.h(@display.label)}</title>
          <updated>#{Time.current.utc.iso8601}</updated>
          <link rel="self" href="#{base}/opds" type="application/atom+xml;profile=opds-catalog;kind=acquisition"/>
          <entry>
            <id>urn:hob:display:#{@display.id}:#{epub.digest}</id>
            <title>#{ERB::Util.h(epub.title)}</title>
            <updated>#{Time.current.utc.iso8601}</updated>
            <link rel="http://opds-spec.org/acquisition" href="#{base}/editions/latest.epub" type="application/epub+zip"/>
          </entry>
        </feed>
      XML
    end
  end

  private

  def post_epub
    posts = @display.reader? ? @display.posts.reader.live.order(created_at: :desc).to_a : []
    Displays::Epub.build(@display, posts)
  end

  def schedule!(seconds)
    response.headers["X-Salver-Now"] = Time.current.to_i.to_s
    response.headers["X-Salver-Next-Wake-In"] = seconds.to_i.to_s
  end

  def conditional(digest)
    etag = %("#{digest}")
    response.headers["ETag"] = etag
    response.headers["Cache-Control"] = "private, no-cache"
    return head(:not_modified) if request.headers["If-None-Match"].to_s.split(",").map(&:strip).include?(etag)

    yield
  end
end

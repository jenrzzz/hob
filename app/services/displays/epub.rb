require "zlib"

module Displays
  # The post, for a reader (DISPLAY.md, "Posts"): every live reader post for
  # one display, newest first, one chapter each, packed as an EPUB 3 the
  # reader's CrossPoint renders. A cover page lists them. Built on each
  # request: it is a few kilobytes of string work, and its digest is the
  # ETag, so an unchanged post costs the reader one 304.
  #
  # The zip is written here, stored and not deflated: EPUB wants `mimetype`
  # first and uncompressed, the files are small, and it spares a gem.
  module Epub
    KEEP = %w[p h1 h2 h3 h4 h5 h6 ul ol li blockquote pre code em strong i b a br hr table thead tbody tr th td figure figcaption sup sub dl dt dd].freeze
    DROP = %w[script style noscript iframe form button input select textarea svg canvas video audio picture source nav header
              footer aside object embed template math head title link meta].freeze
    MAX_CHAPTER = 200_000

    Built = Struct.new(:bytes, :digest, :title, :edition, keyword_init: true)

    module_function

    def build(display, posts, now: Time.current)
      date = now.in_time_zone(Displays.zone).to_date
      title = posts.any? ? "hob · #{date.strftime('%b %-d')}" : "hob"
      chapters = posts.map.with_index(1) { |post, i| chapter(post, i) }
      files = { "mimetype" => "application/epub+zip", "META-INF/container.xml" => CONTAINER }
      files["OEBPS/cover.xhtml"] = xhtml(title, cover_body(title, posts, display))
      chapters.each { |c| files["OEBPS/#{c[:href]}"] = c[:xhtml] }
      chapters.each { |c| c[:images].each { |name, (_type, bytes)| files["OEBPS/#{name}"] = bytes } }
      files["OEBPS/nav.xhtml"] = nav(title, chapters)
      files["OEBPS/content.opf"] = opf(title, display, date, chapters)
      bytes = zip(files)
      Built.new(bytes: bytes, digest: Digest::SHA256.hexdigest(content_digest_basis(display, posts)), title: title, edition: date.iso8601)
    end

    # What the digest is of: the posts and the day, not the zip's bytes, so
    # rebuilding the same post gives the same ETag.
    def content_digest_basis(display, posts)
      JSON.generate([ display.id, posts.map { |p| [ p.id, p.updated_at.to_f ] } ])
    end

    # The readable part of a page, as XHTML a small reader can lay out:
    # the article (or main, or body), without chrome, scripts or images.
    def readable(html)
      document = Nokogiri::HTML(html)
      root = document.at_css("article") || document.at_css("main") || document.at_css("body") || document
      root.css(DROP.join(", ")).remove
      root.css("img").remove
      root.traverse { |node| node.remove if node.comment? }
      root.css("*").each do |node|
        if KEEP.include?(node.name)
          node.attributes.each_key { |name| node.remove_attribute(name) unless node.name == "a" && name == "href" }
        else
          node.replace(node.children)
        end
      end
      root.inner_html.gsub(/\n{3,}/, "\n\n").strip.first(MAX_CHAPTER)
    end

    def chapter(post, index)
      images = {}
      body = if (image = post.content["image"])
        ext = image["media_type"].split("/").last.sub("jpeg", "jpg")
        name = "image-#{index}.#{ext}"
        images[name] = [ image["media_type"], Base64.strict_decode64(image["data"]) ]
        %(<p><img src="#{name}" alt=""/></p>)
      else
        xhtml_fragment(Pages.body_html(post.content).to_s)
      end
      source = post.content["url"] ? %(<p class="source">#{escape(post.content['url'])}</p>) : ""
      byline = %(<p class="byline">#{escape(post.author&.name.to_s)} · #{post.created_at.in_time_zone(Displays.zone).strftime('%b %-d, %-H:%M')}</p>)
      { href: "post-#{index}.xhtml", title: post.title, images: images,
        xhtml: xhtml(post.title, "<h1>#{escape(post.title)}</h1>#{byline}#{source}#{body}") }
    end

    def cover_body(title, posts, display)
      return "<h1>#{escape(title)}</h1><p>Nothing has been sent to #{escape(display.label)} yet.</p>" if posts.empty?

      items = posts.map { |p| "<li>#{escape(p.title)}</li>" }.join
      "<h1>#{escape(title)}</h1><ul>#{items}</ul>"
    end

    def xhtml_fragment(html)
      Nokogiri::HTML::DocumentFragment.parse(html).to_xhtml(encoding: "UTF-8")
    end

    def xhtml(title, body)
      <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE html>
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
        <head><meta charset="UTF-8"/><title>#{escape(title)}</title></head>
        <body>#{body}</body>
        </html>
      XML
    end

    def nav(title, chapters)
      items = chapters.map { |c| %(<li><a href="#{c[:href]}">#{escape(c[:title])}</a></li>) }.join
      xhtml(title, %(<nav epub:type="toc" id="toc"><h1>#{escape(title)}</h1><ol><li><a href="cover.xhtml">Contents</a></li>#{items}</ol></nav>))
    end

    def opf(title, display, date, chapters)
      images = chapters.flat_map { |c| c[:images].map { |name, (type, _)| [ name, type ] } }
      manifest = [ %(<item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>),
                   %(<item id="cover" href="cover.xhtml" media-type="application/xhtml+xml"/>) ]
      manifest += chapters.map.with_index(1) { |c, i| %(<item id="post#{i}" href="#{c[:href]}" media-type="application/xhtml+xml"/>) }
      manifest += images.map.with_index(1) { |(name, type), i| %(<item id="img#{i}" href="#{name}" media-type="#{type}"/>) }
      spine = [ %(<itemref idref="cover"/>) ] + chapters.each_index.map { |i| %(<itemref idref="post#{i + 1}"/>) }
      <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:identifier id="uid">urn:hob:display:#{display.id}:#{date.iso8601}</dc:identifier>
            <dc:title>#{escape(title)}</dc:title>
            <dc:creator>hob</dc:creator>
            <dc:language>en</dc:language>
            <meta property="dcterms:modified">#{Time.current.utc.strftime('%Y-%m-%dT%H:%M:%SZ')}</meta>
          </metadata>
          <manifest>#{manifest.join}</manifest>
          <spine>#{spine.join}</spine>
        </package>
      XML
    end

    CONTAINER = <<~XML.freeze
      <?xml version="1.0" encoding="UTF-8"?>
      <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
        <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
      </container>
    XML

    def escape(text)
      ERB::Util.html_escape(text.to_s)
    end

    # A stored (uncompressed) zip of name => bytes, in order.
    def zip(files)
      out = "".b
      central = "".b
      files.each do |name, data|
        data = data.to_s.b
        name = name.b
        crc = Zlib.crc32(data)
        offset = out.bytesize
        header = [ 0x04034b50, 20, 0, 0, 0, 0x21, crc, data.bytesize, data.bytesize, name.bytesize, 0 ].pack("VvvvvvVVVvv")
        out << header << name << data
        central << [ 0x02014b50, 20, 20, 0, 0, 0, 0x21, crc, data.bytesize, data.bytesize, name.bytesize, 0, 0, 0, 0, 0, offset ]
          .pack("VvvvvvvVVVvvvvvVV") << name
      end
      directory_at = out.bytesize
      out << central << [ 0x06054b50, 0, 0, files.size, files.size, central.bytesize, directory_at, 0 ].pack("VvvvvVVv")
    end
  end
end

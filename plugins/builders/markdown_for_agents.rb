require "reverse_markdown"
require "nokogiri"

# Pre-generates a `.md` twin for every `.html` page in the build output, so
# Cloudflare can URL-rewrite `Accept: text/markdown` requests to the markdown
# version. Pairs with Cloudflare Transform Rules: docs/cloudflare-agent-rules.md.
class Builders::MarkdownForAgents < SiteBuilder
  # Controls, decoration and page furniture that mean nothing as text.
  JUNK = "nav, footer, script, style, noscript, link, svg, form, label, button, input, " \
    "[aria-hidden=true], [class$=__anchor-link], a[title='Copy link'], img[alt=''], img:not([alt])".freeze

  def build
    hook :site, :post_write do
      count = Dir.glob(File.join(site.config["destination"], "**", "*.html")).count do |path|
        next if path.include?("/_bridgetown/")

        md = markdown_for(File.read(path))
        File.write(path.sub(/\.html\z/, ".md"), md) if md
      end

      Bridgetown.logger.info "MarkdownForAgents:", "wrote #{count} .md twin(s)"
    end
  end

  private

  def markdown_for(html)
    doc = Nokogiri::HTML(html)

    # The edge rewrites every "/" URL, so a redirect stub without a twin is a 404 there.
    if (refresh = doc.at_css('meta[http-equiv="refresh"]'))
      return "# This page has moved\n\nIt is now at <#{absolute(refresh["content"][/url=(.+)\z/, 1])}>.\n"
    end

    main = doc.at_css("main") || doc.at_css("article") || doc.at_css("body")
    return unless main

    main.css(JUNK).remove
    main.css("dt").each { _1.name = "h3" }
    main.css("dd").each { _1.name = "p" }
    main.css("li > span + span").each { _1.prepend_child(": ") }
    main.css("figcaption:has(> span)").each { |el| el.content = el.element_children.map { _1.text.strip }.join(", ") }
    main.css("[href], [src]").each do |el|
      %w[href src].each { |attr| el[attr] = absolute(el[attr]) if el[attr] }
    end

    md = ReverseMarkdown.convert(main.inner_html, unknown_tags: :bypass, github_flavored: true)
      .gsub("&nbsp;", " ")
      .gsub(/^( *)- *\n\s+(?=\S)/, '\1- ')       # "- " alone on a line, its text on the next
      .gsub(/(\]\([^)\s]*\))(?=\[)/, '\1 ')      # links that sit side by side
      .strip
    "#{md}\n" unless md.empty?
  end

  def absolute(url) = url.match?(%r{\A/(?!/)}) ? "#{site.config.url}#{url}" : url
end

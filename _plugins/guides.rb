# frozen_string_literal: true

require "uri"

# Turns the plain Markdown files under guides/<category>/**.md into site pages.
#
# - No front matter is needed in the guide files. The page title is the first "# Heading".
# - Ordering and descriptions come from _data/guides.yml. Folders not listed there are
#   still picked up and appended at the end.
# - Files are ordered: study plan / README first, then by the numbers in their names
#   (week-2 before week-10, 01- before 02-). Sub-folders become groups.
# - Relative links between guide files ([x](modules/01-a.md)) are rewritten to page URLs.
# - The navigation tree is exposed to templates as site.data.guide_tree.
#
# Pages are built from the files at generate time, so the raw .md files are dropped from the
# output (they would otherwise be copied as downloads next to the rendered pages).

module Guides
  class Generator < Jekyll::Generator
    safe true
    priority :normal

    ROOT = 'guides'

    def generate(site)
      root = File.join(site.source, ROOT)
      return unless Dir.exist?(root)

      cfg = site.data['guides'] || {}
      categories_cfg = cfg['categories'] || {}

      site.static_files.reject! do |f|
        f.relative_path.start_with?("/#{ROOT}/") && f.extname == '.md'
      end

      folders = Dir.children(root).select { |d| File.directory?(File.join(root, d)) }.sort
      slugs = (categories_cfg.keys + folders).uniq

      categories = {}
      path_to_url = {}

      slugs.each do |slug|
        ccfg = categories_cfg[slug] || {}
        if ccfg['url'] # standalone page that lives outside the generator
          categories[slug] = standalone(slug, ccfg)
          next
        end
        next unless folders.include?(slug)

        categories[slug] = build_category(site, root, slug, ccfg, path_to_url)
      end

      sections = build_sections(cfg['sections'] || [], categories)
      site.data['guide_tree'] = { 'sections' => sections, 'categories' => categories }

      categories.each_value do |cat|
        next unless cat['items']

        link_neighbours(cat)
        add_category_page(site, cat)
        cat['items'].each { |item| add_item_page(site, cat, item, path_to_url) }
      end
    end

    private

    # ---- tree building ----------------------------------------------------

    def standalone(slug, ccfg)
      {
        'slug' => slug, 'title' => ccfg['title'] || titleize(slug), 'label' => ccfg['label'],
        'description' => ccfg['description'], 'url' => ccfg['url'], 'external' => ccfg.fetch('external', false),
        'count' => ccfg.fetch('count', 1)
      }
    end

    def build_sections(sections_cfg, categories)
      listed = []
      sections = sections_cfg.map do |s|
        slugs = (s['categories'] || []).select { |c| categories.key?(c) }
        listed.concat(slugs)
        { 'title' => s['title'], 'categories' => slugs }
      end
      rest = categories.keys - listed
      sections << { 'title' => 'More', 'categories' => rest } unless rest.empty?
      sections
    end

    def build_category(site, root, slug, ccfg, path_to_url)
      dir = File.join(root, slug)
      group_titles = ccfg['groups'] || {}
      items = Dir.glob(File.join(dir, '**', '*.md')).map { |p| read_item(p, dir, slug) }
      items.sort_by! { |i| i[:sort] }

      seen = {}
      items.each do |item|
        url = item['url']
        n = 1
        while seen[url]
          n += 1
          url = item['url'].sub(%r{/\z}, "-#{n}/")
        end
        item['url'] = url
        seen[url] = true
        path_to_url[File.expand_path(item[:path])] = url
      end

      groups = []
      items.group_by { |i| i[:group_dir] }.each do |group_dir, list|
        groups << {
          'dir' => group_dir,
          'number' => group_dir && group_dir[/\A\d+/]&.to_i,
          'title' => group_dir && (group_titles[group_dir] || titleize(group_dir.sub(/\A\d+-/, ''))),
          'items' => list
        }
      end

      {
        'slug' => slug,
        'title' => ccfg['title'] || titleize(slug),
        'label' => ccfg['label'],
        'description' => ccfg['description'],
        'url' => "/#{ROOT}/#{slug}/",
        'count' => items.size,
        'groups' => groups,
        'items' => items,
        'minutes' => items.sum { |i| i['minutes'] }
      }
    end

    def read_item(path, category_dir, category_slug)
      raw = File.read(path, encoding: 'UTF-8').sub(/\A\uFEFF/, '').gsub("\r\n", "\n")
      title_match = raw.match(/^# +(.+?)\s*$/)
      body = title_match ? raw.sub(title_match[0], '').sub(/\A\s*\n/, '') : raw
      rel = path.sub("#{category_dir}/", '')
      parts = rel.split('/')
      group_dir = parts.size > 1 ? parts.first : nil
      base = File.basename(path, '.md')

      file_slug = slugify(group_dir ? base.sub(/\A\d+-/, '') : base)
      file_slug = 'overview' if file_slug == 'readme'
      url = ["/#{ROOT}", category_slug, group_dir && slugify(group_dir.sub(/\A\d+-/, '')), file_slug]
            .compact.join('/') + '/'

      rank = base =~ /study[-_ ]?plan|\Areadme\z/i ? 0 : 1
      {
        'title' => title_match ? clean_inline(title_match[1]) : titleize(base),
        'url' => url,
        'summary' => summary_of(body),
        'minutes' => [(body.split.size / 200.0).ceil, 1].max,
        :path => path,
        :body => body,
        :group_dir => group_dir,
        :sort => [group_dir ? 1 : 0, natural_key(group_dir.to_s), rank, natural_key(base)]
      }
    end

    # Shown under each title in listings: the first blockquote ("> **TLDR:** ...").
    def summary_of(body)
      line = body.lines.find { |l| l.start_with?('>') && l.gsub(/[>*\s]/, '').length > 20 }
      return nil unless line

      text = clean_inline(line.sub(/\A>\s*/, '').sub(/\A\*\*[^*]+:\*\*\s*/, ''))
      text.length > 190 ? "#{text[0, 187].sub(/\s+\S*\z/, '')}…" : text
    end

    def clean_inline(text)
      text.gsub(/\[([^\]]+)\]\([^)]*\)/, '\1').gsub(/[*_`]/, '').strip
    end

    def natural_key(str)
      str.scan(/\d+|\D+/).map { |s| s =~ /\A\d+\z/ ? [0, s.to_i, ''] : [1, 0, s.downcase] }
    end

    def slugify(str)
      str.downcase.gsub(/[^a-z0-9]+/, '-').gsub(/\A-+|-+\z/, '')
    end

    def titleize(str)
      str.tr('-_', '  ').split.map(&:capitalize).join(' ')
    end

    def link_neighbours(cat)
      cat['items'].each_with_index do |item, i|
        item['prev'] = i.positive? ? brief(cat['items'][i - 1]) : nil
        item['next'] = i < cat['items'].size - 1 ? brief(cat['items'][i + 1]) : nil
      end
    end

    def brief(item)
      { 'title' => item['title'], 'url' => item['url'] }
    end

    # ---- page creation ----------------------------------------------------

    def add_category_page(site, cat)
      page = Jekyll::PageWithoutAFile.new(site, site.source, cat['url'].sub(%r{\A/}, ''), 'index.md')
      page.content = ''
      page.data.merge!(
        'layout' => 'guide-category', 'title' => cat['title'], 'permalink' => cat['url'],
        'category_slug' => cat['slug'], 'description' => cat['description']
      )
      site.pages << page
    end

    def add_item_page(site, cat, item, path_to_url)
      group = cat['groups'].find { |g| g['items'].any? { |i| i.equal?(item) } }
      page = Jekyll::PageWithoutAFile.new(site, site.source, item['url'].sub(%r{\A/}, ''), 'index.md')
      page.content = rewrite_links(item[:body], item[:path], path_to_url)
      page.data.merge!(
        'layout' => 'guide', 'title' => item['title'], 'permalink' => item['url'],
        'category_slug' => cat['slug'], 'category_title' => cat['title'], 'category_url' => cat['url'],
        'group_title' => group && group['title'], 'minutes' => item['minutes'],
        'prev' => item['prev'], 'next' => item['next'], 'description' => item['summary'],
        'guide_page' => true,
        'render_with_liquid' => false # guides contain {{ }} / {% %} in code samples
      )
      site.pages << page
    end

    # [text](other-file.md#anchor) -> [text](/guides/.../#anchor) when the target is a guide page.
    def rewrite_links(body, source_path, path_to_url)
      body.gsub(/(?<!!)\]\(([^)\s]+?\.md)(#[^)\s]*)?\)/) do
        target = Regexp.last_match(1)
        frag = Regexp.last_match(2).to_s
        next Regexp.last_match(0) if target =~ %r{\A[a-z][a-z0-9+.-]*:}i

        resolved = File.expand_path(URI.decode_www_form_component(target.gsub('+', '%2B')),
                                    File.dirname(source_path))
        url = path_to_url[resolved]
        url ? "](#{url}#{frag})" : Regexp.last_match(0)
      end
    end
  end
end

# Wrap tables so wide ones scroll sideways instead of squeezing their columns.
Jekyll::Hooks.register :pages, :post_convert do |page|
  next unless page.data['guide_page']

  page.content = page.content.gsub('<table', '<div class="table-wrap"><table').gsub('</table>', '</table></div>')
end

# Table of contents. Built from the final HTML (data set after conversion is not visible to
# layouts), then dropped into the placeholders left by _includes/guide-toc.html and guide.html:
#   <!--guide-toc-->         the sticky side panel
#   <!--guide-toc-inline-->  the collapsible box shown on small screens
module Guides
  module Toc
    module_function

    # h2 entries, each with its h3 headings as children (h3s before the first h2 are skipped).
    def outline(html)
      toc = []
      html.scan(%r{<h([23]) id="([^"]+)">(.*?)</h\1>}m) do |level, id, inner|
        entry = { id: id, title: inner.gsub(/<[^>]+>/, '').strip, children: [] }
        if level == '2'
          toc << entry
        elsif toc.any?
          toc.last[:children] << entry
        end
      end
      toc
    end

    def side_panel(toc)
      return '' if toc.empty?

      items = toc.map do |h|
        sub = h[:children].map { |c| "<li>#{link(c)}</li>" }.join
        sub = sub.empty? ? '' : "<ol>#{sub}</ol>"
        "<li>#{link(h)}#{sub}</li>"
      end
      %(<p class="guide-toc-title">On this page</p><ol class="guide-toc-list">#{items.join}</ol>)
    end

    def inline_box(toc)
      return '' if toc.size < 3

      items = toc.map { |h| %(<li><a href="##{h[:id]}">#{h[:title]}</a></li>) }.join
      %(<details class="toc toc--inline"><summary>On this page</summary><ol>#{items}</ol></details>)
    end

    def link(h)
      %(<a href="##{h[:id]}" data-toc-id="#{h[:id]}">#{h[:title]}</a>)
    end
  end
end

Jekyll::Hooks.register :pages, :post_render do |page|
  next unless page.data['guide_page'] && page.output.include?('<!--guide-toc')

  main = page.output[%r{<article class="prose guide-body">.*</article>}m] || ''
  toc = Guides::Toc.outline(main)
  page.output = page.output
                    .sub('<!--guide-toc-->') { Guides::Toc.side_panel(toc) }
                    .sub('<!--guide-toc-inline-->') { Guides::Toc.inline_box(toc) }
end

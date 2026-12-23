module ApplicationHelper
  # The build that a system installs, or nil: the newest official build,
  # because every system has the official repositories. Without one, the
  # newest build of the devel and third-party repositories.
  def preferred_build(builds) = builds.max_by { [ it.tier == "official" ? 1 : 0, it.build_time || Time.at(0) ] }

  # A number of packages, such as 1,234 packages, or nil without one. In a
  # search field on mobile, the stylesheet hides the word.
  def result_count(total) = (safe_join([ number_with_delimiter(total), tag.span(" #{"package".pluralize(total)}", class: "unit") ]) if total)

  # The search for a package of an update, filtered by the distribution
  # and architecture of the update. noarch is no choice there.
  def update_search_path(name, distro, arch) = root_path({ q: name, pkg: name, distro:, arch: arch.presence_in(HomeController::ARCHES) }.compact)

  # A link to the RPM file of a build, with the text, by default the file name,
  # and the size of the file after it. Nothing if the build has no file path
  # or its repository is gone. With installed, the size after the install follows,
  # which the stylesheet hides on mobile.
  def download_link(build, repository, text: nil, installed: false)
    url = build.download_url(repository) or return
    file = File.basename(url)
    link = link_to text || file, url, class: "download", title: "Download #{file}", "aria-label": "Download #{file}", data: { turbo_frame: "_top" }
    return link unless build.package_size

    installed_size = tag.span(" · #{number_to_human_size(build.installed_size)} installed", class: "installed") if installed && build.installed_size
    safe_join([ link, tag.span(safe_join([ number_to_human_size(build.package_size), installed_size ]), class: "size") ], " ")
  end

  # A pill with the text, such as a tier (official, devel or third-party) such as official.
  def badge(text, title: nil)
    tag.span(text, class: "badge #{text}", title:) if text.present?
  end

  # A note for a repository of the devel or third-party tier, else nil.
  def tier_note(tier) = ("This repository is not officially supported by openSUSE." if tier.present? && tier != "official")

  # The tier as a badge, with the tier note about the repository as its tooltip.
  def tier_badge(tier) = badge(tier, title: tier_note(tier))

  # The inner SVG markup of each icon, drawn on 16 by 16 pixels.
  ICONS = {
    repository: '<ellipse cx="8" cy="3.5" rx="5.5" ry="2"/><path d="M2.5 3.5v9c0 1.1 2.5 2 5.5 2s5.5-.9 5.5-2v-9M2.5 8c0 1.1 2.5 2 5.5 2s5.5-.9 5.5-2"/>',
    distribution: '<circle cx="8" cy="8" r="6"/><circle cx="8" cy="8" r="1.5"/>',
    search: '<circle cx="7" cy="7" r="4.5"/><path d="m14 14-3.5-3.5"/>',
    clear: '<path d="m4 4 8 8M12 4l-8 8"/>',
    back: '<path d="M13 8H3M7 4 3 8l4 4"/>',
    forward: '<path d="M3 8h10M9 4l4 4-4 4"/>',
    copy: '<rect x="5.5" y="5.5" width="8" height="8" rx="1.5"/><path d="M10.5 5.5v-2A1.5 1.5 0 0 0 9 2H3.5A1.5 1.5 0 0 0 2 3.5V9a1.5 1.5 0 0 0 1.5 1.5h2"/>',
    check: '<path d="m3 8.5 3 3 7-7"/>',
    feed: '<path d="M3 2.5A10.5 10.5 0 0 1 13.5 13M3 7a6 6 0 0 1 6 6"/><circle cx="3.75" cy="12.25" r="1"/>',
    external: '<path d="M9.5 2.5h4v4M13.5 2.5 7.5 8.5M11.5 9.5v3a1 1 0 0 1-1 1h-7a1 1 0 0 1-1-1v-7a1 1 0 0 1 1-1h3"/>'
  }.transform_values { it.html_safe.freeze }.freeze

  # A decorative icon. Screen readers skip it.
  def icon(name)
    tag.svg(ICONS.fetch(name), class: "icon icon-#{name}", viewBox: "0 0 16 16", width: 16, height: 16, fill: "none", stroke: "currentColor",
      "stroke-width": 1.5, "stroke-linecap": "round", "stroke-linejoin": "round", "aria-hidden": true)
  end

  # The text, escaped, with each of the words marked where it occurs, in any case.
  def mark_words(text, words)
    return text if words.empty?

    pattern = Regexp.new("(#{words.map { Regexp.escape(it) }.join("|")})", Regexp::IGNORECASE)
    # split puts the matches of the group at the odd indexes.
    safe_join(text.to_s.split(pattern).each_with_index.map { |part, i| i.odd? ? tag.mark(part) : part })
  end

  # A link with an icon before its text.
  def icon_link(name, text, url, **options)
    link_to safe_join([ icon(name), text ]), url, **options
  end

  # The zypper commands that add a repository to a system.
  def addrepo_command(repository)
    "sudo zypper addrepo --refresh #{Shellwords.escape(repository.public_url)} #{Shellwords.escape(repository.key)}"
  end

  # The zypper command that installs a package from builds of one
  # distribution and architecture. If only devel or third-party repositories
  # have them, it first adds the repository of the newest build, which the
  # system does not have. repositories: { key => Repository }.
  def install_command(name, builds, repositories)
    install = "sudo zypper install #{Shellwords.escape(name)}"
    build = preferred_build(builds)
    return install if build.nil? || build.tier == "official"

    repository = repositories[build.repo] or return install
    "#{addrepo_command(repository)}\n#{install}"
  end

  # The support label, as a warning pill after the end of life.
  def support_tag(distribution)
    label = distribution.support_label or return
    tag.span(label, class: distribution.end_of_life? ? "status end-of-life" : "muted")
  end

  # Web addresses and bug, CVE and GitHub references in changelog text, such
  # as https://example.org, bsc#1234567, boo#1234567, CVE-2026-1234 or
  # gh#owner/repo#12.
  # A web address does not end with a punctuation mark.
  REFERENCE = %r{\b(?:(https?://[^\s<>"']*[^\s<>"'.,;:!?)\]])|(?:bsc|bnc)#(\d+)|boo#(\d+)|(CVE-\d{4}-\d+)|gh#([\w.-]+/[\w.-]+)#(\d+))}i

  # The text, escaped, with each reference as a link that opens in a new tab.
  def link_references(text)
    text = text.to_s
    parts = []
    position = 0
    text.scan(REFERENCE) do
      match = $~
      reference, url, bug, boo, cve, repo, issue = match.to_a
      url ||= if bug then "https://bugzilla.suse.com/show_bug.cgi?id=#{bug}"
      elsif boo then "https://bugzilla.opensuse.org/show_bug.cgi?id=#{boo}"
      elsif cve then "https://www.suse.com/security/cve/#{cve.upcase}/"
      else "https://github.com/#{repo}/issues/#{issue}"
      end
      parts << text[position...match.begin(0)] << link_to(reference, url, target: "_blank", rel: "nofollow noopener")
      position = match.end(0)
    end
    safe_join(parts << text[position..])
  end

  # Only http and https links, because package metadata comes from the repositories.
  def web_url?(url)
    url.to_s.match?(%r{\Ahttps?://}i)
  end

  def time_tag(time)
    return "" unless time

    words = time_ago_in_words(time)
    tag.time(time.future? ? "in #{words}" : "#{words} ago", datetime: time.utc.iso8601, title: time.utc.iso8601)
  end
end

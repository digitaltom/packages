module ApplicationHelper
  # [ [ distribution, newest build ] ] of a package, in the order of the
  # distributions. With distro or arch, only of the matching builds.
  def newest_versions(package, distributions, distro: nil, arch: nil)
    builds = package.builds.select { it.matches?(distro, arch) }.group_by(&:distro)
    distributions.filter_map do |distribution|
      next unless builds.key?(distribution.key)

      [ distribution, builds[distribution.key].max_by { it.build_time || Time.at(0) } ]
    end
  end

  # A download icon, after text if given, that links to the RPM file of a
  # build. Nothing if the build has no file path or its repository is gone.
  def download_link(build, repository, text: nil)
    url = build.download_url(repository) or return
    label = "Download #{File.basename(url)}"
    link_to url, class: "download", title: label, "aria-label": label, data: { turbo_frame: "_top" } do
      safe_join([ text, DOWNLOAD_ICON ].compact)
    end
  end

  DOWNLOAD_ICON = '<svg viewBox="0 0 16 16" width="16" height="16" fill="none" stroke="currentColor" stroke-width="1.5" ' \
    'stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M8 2v8M4.5 6.5 8 10l3.5-3.5M2.5 13.5h11"></path></svg>'
    .html_safe.freeze

  # The support label, as a warning pill after the end of life.
  def support_tag(distribution)
    label = distribution.support_label or return
    tag.span(label, class: distribution.end_of_life? ? "status end-of-life" : "muted")
  end

  # Only http and https links, because package metadata comes from the repositories.
  def web_url?(url)
    url.to_s.match?(%r{\Ahttps?://}i)
  end

  def time_tag(time)
    return "" unless time

    tag.time("#{time_ago_in_words(time)} ago", datetime: time.utc.iso8601, title: time.utc.iso8601)
  end
end

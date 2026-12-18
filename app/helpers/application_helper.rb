module ApplicationHelper
  # [ [ distribution, newest build ] ] of a package, in the order of the
  # distributions. With distro or arch, only of the matching builds. As in the
  # search, an architecture also matches noarch.
  def newest_versions(package, distributions, distro: nil, arch: nil)
    builds = package.builds.select { (!distro || it.distro == distro) && (!arch || [ arch, "noarch" ].include?(it.arch)) }
      .group_by(&:distro)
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
      icon = tag.svg(tag.path(d: "M8 2v8M4.5 6.5 8 10l3.5-3.5M2.5 13.5h11"), viewBox: "0 0 16 16", width: 16, height: 16,
        fill: "none", stroke: "currentColor", "stroke-width": 1.5, "stroke-linecap": "round", "stroke-linejoin": "round",
        "aria-hidden": true)
      safe_join([ text, icon ].compact)
    end
  end

  # "supported until 2027-11-30", or an "end of life 2027-11-30" warning pill after that day.
  # Nothing for a rolling distribution.
  def support_tag(distribution)
    date = distribution.supported_until or return
    if distribution.end_of_life?
      tag.span("end of life #{date.iso8601}", class: "status end-of-life")
    else
      tag.span("supported until #{date.iso8601}", class: "muted")
    end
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

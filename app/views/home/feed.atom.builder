# The entries of the landing page: patch advisories and new versions, newest first.
name = [ @package&.name, @distributions.find { it.key == @distro }&.name ].compact.join(" in ").presence
atom_feed(root_url: root_url, schema_date: 2026) do |feed|
  feed.title [ "openSUSE packages: updates", name ].compact.join(" of ")
  feed.updated @entries.first&.then { it.try(:issued_at) || it.version_changed_at } || Time.at(0)

  @entries.each do |entry|
    distribution = @update_distributions[entry.repo]
    if entry.is_a?(Advisory)
      package = entry.packages.first || {}
      title = entry.title.presence || entry.advisory_id
      url = package["name"] ? request.base_url + update_search_path(package["name"], distribution&.key, package["arch"]) : root_url
      feed.entry(entry, url:, published: entry.issued_at, updated: entry.issued_at) do |item|
        item.title [ "Patch advisory: #{title}", distribution&.name ].compact.join(" · ")
        item.content tag.pre(link_references(entry.description)), type: "html" if entry.description.present?
      end
    else
      changelog = @version_changelogs[[ entry.repo, entry.source_rpm ]]&.entries&.first
      where = distribution&.shared? ? entry.repo : distribution&.name
      feed.entry(entry, id: "tag:#{request.host},2026:Build/#{entry.repo}/#{entry.name}/#{entry.version}",
        url: request.base_url + update_search_path(entry.name, entry.distro, entry.arch), published: entry.version_changed_at, updated: entry.version_changed_at) do |item|
        item.title [ "#{entry.name} #{entry.version}", where ].compact.join(" · ")
        item.content tag.pre(link_references(changelog["text"])), type: "html" if changelog
      end
    end
  end
end

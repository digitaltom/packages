# A security or bug fix advisory of one repository, from updateinfo.xml.
# RepositoryImport writes these documents.
class Advisory
  include Mongoid::Document

  field :repo, type: String
  # Such as openSUSE-SU-2024:0123-1.
  field :advisory_id, type: String
  # security, recommended, optional or feature.
  field :type, type: String
  # low, moderate, important or critical. Not every advisory has one.
  field :severity, type: String
  field :title, type: String
  field :description, type: String
  field :issued_at, type: Time
  # [ { "type" (cve or bugzilla), "id", "href", "title" } ]
  field :references, type: Array, default: []
  # The binary packages that the advisory released: [ { "name", "epoch", "version", "release", "arch" } ]
  field :packages, type: Array, default: []

  index({ repo: 1, advisory_id: 1 }, unique: true)
  # For Build#advisories.
  index({ "packages.name" => 1, repo: 1, issued_at: -1 })
  # For Advisory.latest.
  index({ issued_at: -1 })
  # For Advisory.latest of some repositories.
  index({ repo: 1, issued_at: -1 })

  # { advisory => Changelog } of the source RPM of the first package of each
  # advisory, where the catalog has the build of that version in the repository.
  # The changelogs hold only their keys, because the pages load the entries when a toggle opens.
  def self.changelogs(advisories)
    firsts = advisories.to_h { [ it, it.packages.first ] }.compact
    packages = Package.where(:name_key.in => firsts.values.map { Package.key_for(it["name"]) })
      .only(:name_key, "builds.repo", "builds.version", "builds.release", "builds.source_rpm").index_by(&:name_key)
    sources = firsts.to_h do |advisory, first|
      build = packages[Package.key_for(first["name"])]&.builds&.find do
        it.repo == advisory.repo && it.version == first["version"] && it.release == first["release"]
      end
      [ advisory, build&.source_rpm ]
    end.compact
    changelogs = Changelog.by_source(sources.keys.map(&:repo), sources.values, only: %i[repo source_rpm])
    sources.to_h { |advisory, source| [ advisory, changelogs[[ advisory.repo, source ]] ] }.compact
  end

  # The newest advisories of these repositories, or only those that released
  # the binary package with this name, each with only its first
  # package, because an update of a big source package, such as the kernel,
  # lists hundreds. package_count holds the number of different package names.
  # Without description, the advisories hold only whether they have one, for description?.
  def self.latest(limit, repos, name: nil, description: false)
    return [] if repos.empty?

    filter = { repo: { "$in" => repos }, issued_at: { "$ne" => nil } }
    filter["packages.name"] = name if name
    text = description ? { description: 1 } : { has_description: { "$gt" => [ "$description", "" ] } }
    collection.find(filter).sort(issued_at: -1).limit(limit)
      .projection(repo: 1, advisory_id: 1, severity: 1, title: 1, issued_at: 1, packages: { "$slice" => 1 },
        "references.type" => 1, "references.id" => 1, package_count: { "$size" => { "$setUnion" => [ "$packages.name", [] ] } }, **text)
      .map { instantiate(it) }
  end

  # The number of different package names, as Advisory.latest counts them before it cuts the packages.
  def package_count = attributes["package_count"]

  # The title, or the advisory ID without one.
  def display_title = title.presence || advisory_id

  # Whether the advisory has a description, also if Advisory.latest left the description out.
  def description? = attributes.fetch("has_description") { super() }

  # What the advisory fixes, such as "Fixes 3 CVEs, 1 bug", or nil. Each CVE
  # also has a bug, so the bug count leaves out one bug for each CVE.
  def reference_counts
    counts = references.uniq { it.values_at("type", "id") }.map { it["type"] }.tally
    cves = counts["cve"].to_i
    bugs = [ counts["bugzilla"].to_i - cves, 0 ].max
    fixes = { "CVE" => cves, "bug" => bugs }.select { |_, count| count.positive? }.map { |word, count| "#{count} #{word.pluralize(count)}" }
    "Fixes #{fixes.join(", ")}" if fixes.any?
  end
end

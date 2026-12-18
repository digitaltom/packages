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

  # { advisory => Changelog } of the source RPM of the first package of each
  # advisory, where the catalog has the build of that version in the repository.
  # ponytail: loads the whole changelog of each listed update. Load it in a lazy Turbo Frame when it opens if the landing page gets heavy.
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
    changelogs = Changelog.where(:repo.in => sources.keys.map(&:repo), :source_rpm.in => sources.values)
      .index_by { [ it.repo, it.source_rpm ] }
    sources.to_h { |advisory, source| [ advisory, changelogs[[ advisory.repo, source ]] ] }.compact
  end

  # The newest advisories, each with only its first package, because an
  # update of a big source package, such as the kernel, lists hundreds.
  def self.latest(limit)
    collection.find(issued_at: { "$ne" => nil }).sort(issued_at: -1).limit(limit)
      .projection(repo: 1, advisory_id: 1, severity: 1, title: 1, issued_at: 1, packages: { "$slice" => 1 }).map { instantiate(it) }
  end
end

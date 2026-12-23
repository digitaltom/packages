# One document per package name. RepositoryImport writes these documents with
# bulk writes, which skip Mongoid callbacks and validations.
class Package
  include Mongoid::Document
  include Mongoid::Timestamps

  field :name, type: String
  field :name_key, type: String
  field :name_tokens, type: Array, default: []
  field :summary, type: String
  field :description, type: String
  field :license, type: String
  field :url, type: String
  # RPM group, such as Productivity/Editors/Vi.
  field :group, type: String
  # AppStream data of an application, from appdata.xml: { "id", "name",
  # "summary", "description" (HTML), "categories", "keywords", "screenshots"
  # (image URLs), "icon" (Base64 PNG, 64 by 64 pixels) }. Each key only if the data has it.
  field :app, type: Hash
  # Priority of the repository that supplied the metadata above.
  field :metadata_priority, type: Integer

  embeds_many :builds

  index({ name_key: 1 }, unique: true)
  index({ name_tokens: 1 })
  # Also serves the queries on builds.repo alone, and Package.version_updates.
  index({ "builds.repo" => 1, "builds.version_changed_at" => -1 })
  index({ "builds.distro" => 1, "builds.arch" => 1 })
  index({ "builds.arch" => 1 })
  # For the file search of PackageSearch.
  index({ "builds.files" => 1 })
  index({ name: "text", summary: "text" }, weights: { name: 10, summary: 2 })

  before_validation do
    self.name_key = self.class.key_for(name)
    self.name_tokens = self.class.tokens_for(name)
  end

  def self.key_for(name)
    name.to_s.downcase
  end

  def self.named(name) = find_by(name_key: key_for(name))

  # How far back Package.version_updates looks.
  VERSION_UPDATE_PERIOD = 7.days

  # The newest version updates in these repositories, of all packages or of the
  # package with this name_key, newest first: one Build
  # for each source RPM. It takes the binary package with the name of the
  # source package where there is one, such as vim and not vim-data. If a
  # repository keeps old versions of a package, only the newest counts,
  # because the import stores version_changed_at in all of them.
  # ponytail: the newest version is the one built last, because MongoDB cannot compare in the order of rpm.
  # Store version_changed_at only in the newest builds if a repository rebuilds old versions.
  # ponytail: unwinds every package with an update in the period. Store the updates in their own collection if the landing page gets slow.
  def self.version_updates(repos, limit, name_key: nil)
    return [] if repos.empty?

    recent = { repo: { "$in" => repos }, version_changed_at: { "$gte" => VERSION_UPDATE_PERIOD.ago } }
    collection.aggregate([
      { "$match" => { builds: { "$elemMatch" => recent }, name_key: }.compact },
      { "$unwind" => "$builds" },
      { "$replaceWith" => "$builds" },
      { "$match" => recent },
      # Leaves out the large fields, such as the file list.
      { "$project" => { repo: 1, distro: 1, name: 1, arch: 1, version: 1, release: 1, source_rpm: 1, build_time: 1, version_changed_at: 1 } },
      # One build of each version, of x86_64 where there is one, then only the newest version.
      { "$group" => { _id: { repo: "$repo", name: "$name", version: "$version", release: "$release" }, built: { "$max" => "$build_time" },
        build: { "$top" => { sortBy: { arch: -1 }, output: "$$ROOT" } } } },
      { "$group" => { _id: { repo: "$_id.repo", name: "$_id.name" }, build: { "$top" => { sortBy: { built: -1 }, output: "$build" } } } },
      { "$replaceWith" => "$build" },
      { "$sort" => { version_changed_at: -1, name: 1 } },
      { "$group" => { _id: [ "$repo", { "$ifNull" => [ "$source_rpm", "$name" ] } ], build: { "$first" => "$$ROOT" }, names: { "$addToSet" => "$name" } } },
      { "$sort" => { "build.version_changed_at" => -1, "build.name" => 1 } },
      { "$limit" => limit }
    ]).map do |group|
      build = Build.instantiate(group["build"])
      build.name = build.source_name if group["names"].include?(build.source_name)
      build
    end
  end

  # { key => Repository } of the repositories with builds of this package.
  def repositories = Repository.where(:key.in => builds.map(&:repo).uniq).index_by(&:key)

  # [ config, programs ]: the files of all builds, sorted. The import keeps only
  # the files in /etc, the configuration, and in bin directories, the programs.
  def config_and_programs = builds.flat_map(&:files).uniq.sort.partition { it.start_with?("/etc/") }

  # The parts of the name, split on - _ . +, and every suffix of each part
  # with at least 3 characters, so that a search for "office" finds
  # "libreoffice".
  def self.tokens_for(name)
    key_for(name).split(/[-_.+]/).reject(&:empty?).flat_map do |part|
      (0..[ part.length - 3, 0 ].max).map { part[it..] }
    end.uniq
  end

  def to_param = name

  def distros
    builds.map(&:distro).uniq.sort
  end
end

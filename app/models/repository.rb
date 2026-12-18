class Repository
  include Mongoid::Document
  include Mongoid::Timestamps

  field :key, type: String
  field :project, type: String
  field :name, type: String
  # Where the import downloads the metadata.
  field :base_url, type: String
  # The URL for users, on the pages and in the API. Defaults to base_url.
  field :public_url, type: String
  field :priority, type: Integer, default: 0
  field :tier, type: String, default: "official"
  field :arches, type: Array, default: []
  field :repomd_checksum, type: String
  field :status, type: String, default: "new"
  field :error, type: String
  field :package_count, type: Integer
  field :imported_at, type: Time
  # When the repository published the metadata of the last import.
  field :published_at, type: Time
  field :locked_at, type: Time
  # The highest build of each release package in the last sync that declares
  # an end of support: [ { "name", "epoch", "version", "release", "end_of_life" } ]
  field :release_builds, type: Array, default: []
  # The armored OpenPGP key from repodata/repomd.xml.key, which signs repomd.xml.
  field :signing_key, type: String

  # distro holds the key of the distribution, as in the builds of each package.
  belongs_to :distribution, foreign_key: :distro, primary_key: :key

  index({ key: 1 }, unique: true)
  index({ project: 1, name: 1 }, unique: true)

  validates :key, :project, :name, :base_url, presence: true

  after_destroy do
    remove_builds
    Changelog.where(repo: key).delete_all
    Advisory.where(repo: key).delete_all
  end

  def to_param = key

  # [ epoch, version, release ] of a build hash, for RpmVersion.compare_evr.
  def self.evr(build) = build.values_at("epoch", "version", "release")

  def public_url = super.presence || base_url

  def signing_key_url = "#{public_url}/repodata/repomd.xml.key"

  # The project page on build.opensuse.org, or nil. Only the openSUSE
  # download servers publish OBS repositories, so Packman, the SLE BCI and
  # other servers have none.
  def obs_url = ("https://build.opensuse.org/project/show/#{project}" if base_url.to_s.match?(%r{\Ahttps://[^/]+\.opensuse\.org/}))

  # The details of signing_key, or nil if there is none or it cannot be read.
  def signing_key_details
    @signing_key_details ||= SigningKey.new(signing_key) if signing_key
  rescue SigningKey::Error
    nil
  end

  # A crashed import releases its lock after this time.
  LOCK_TIMEOUT = 1.hour

  # Creates and updates the distributions and repositories from
  # config/repositories.yml, and deletes the ones that the file no longer lists.
  # A failed request raises before the method deletes anything.
  def self.sync_from_config!
    config = Rails.application.config_for(:repositories)
    distributions = config[:distributions].map do |attrs|
      urls = config.slice(:base_url, :public_url).merge(attrs.slice(:base_url, :public_url))
      [ attrs, urls, attrs[:repositories] + devel_repositories(config[:devel_projects], attrs, urls[:base_url]) ]
    end
    # Deletes first, because a new key for the same project and name must not
    # meet the old repository in the unique index.
    where(:key.nin => distributions.flat_map { |*, repos| repos.pluck(:key) }).each(&:destroy)
    Distribution.where(:key.nin => config[:distributions].pluck(:key)).delete_all
    distributions.each_with_index.flat_map do |(attrs, urls, repos), position|
      distribution = Distribution.find_or_initialize_by(key: attrs[:key])
      distribution.update!(name: attrs[:name], url: attrs[:url], position:, end_of_life: attrs[:end_of_life])
      repos.map do |repo|
        repository = find_or_initialize_by(key: repo[:key])
        repository.update!(
          distribution:, project: repo[:project], name: repo[:name],
          priority: repo.fetch(:priority, 0), tier: repo.fetch(:tier, "official"),
          base_url: repo[:url] || "#{urls[:base_url]}/#{repo[:path]}",
          public_url: repo[:url] || (urls[:public_url] && "#{urls[:public_url]}/#{repo[:path]}")
        )
        repository
      end
    end
  end

  # The devel projects that the distribution builds, as repository entries of
  # config/repositories.yml. For each project, the first of the distribution's
  # devel_repositories that the project publishes. Asks the server about all
  # projects at the same time.
  def self.devel_repositories(projects, distribution, base_url)
    names = distribution[:devel_repositories] or return []
    threads = projects.map do |project|
      Thread.new do
        Rails.application.executor.wrap do
          dir = "repositories/#{project.gsub(":", ":/")}"
          name = names.find { Repodata.exist?("#{base_url}/#{dir}/#{it}/repodata/repomd.xml") }
          key = "#{distribution[:key]}-#{project.downcase.gsub("++", "pp").gsub(/[:_]+/, "-")}"
          { key:, project:, name:, path: "#{dir}/#{name}", priority: -10, tier: "devel" } if name
        end
      end.tap { it.report_on_exception = false }
    end
    ActiveSupport::Dependencies.interlock.permit_concurrent_loads { threads.filter_map(&:value) }
  end

  # [ [ distribution, repositories ] ], in the order of the distributions.
  def self.by_distribution(repositories)
    groups = repositories.group_by(&:distro)
    Distribution.ordered.filter_map { |distribution| [ distribution, groups[distribution.key] ] if groups.key?(distribution.key) }
  end

  # Takes the import lock. Returns false if another import holds it.
  def lock!
    locked = self.class.where(id: id)
      .any_of({ locked_at: nil }, { :locked_at.lt => LOCK_TIMEOUT.ago })
      .find_one_and_update({ "$set" => { locked_at: Time.current } })
    locked.present?
  end

  def locked?
    locked_at.present? && locked_at > LOCK_TIMEOUT.ago
  end

  # The repomd.xml files that the repositories publish now, as
  # { key => Repodata::RepomdFile }, with nil where the file could not be read.
  # Reads all files at the same time. With expires_in, caches each file.
  def self.published_repomds(repositories, expires_in: nil)
    threads = repositories.map do |repository|
      Thread.new do
        Rails.application.executor.wrap do
          read = proc { Repodata.repomd(repository.base_url) rescue nil }
          # The members are part of the key: a changed struct must not load an old cached copy.
          key = [ "repomd-file", Repodata::RepomdFile.members, Repodata::DataFile.members, repository.base_url ]
          repomd = expires_in ? Rails.cache.fetch(key, expires_in:, skip_nil: true, &read) : read.call
          [ repository.key, repomd ]
        end
      end
    end
    ActiveSupport::Dependencies.interlock.permit_concurrent_loads { threads.to_h(&:value) }
  end

  # When the repository last published its metadata, as far as we know: the
  # time of the synced metadata, or of newer metadata in repomd, the
  # Repodata::RepomdFile that it publishes now.
  def latest_published_at(repomd)
    [ published_at, repomd&.published_at ].compact.max
  end

  # Status for catalog:status. remote_checksum is the checksum of the
  # repomd.xml that the repository publishes now, or nil if it is unknown.
  def sync_status(remote_checksum)
    return "syncing" if locked?
    return status unless status == "ok"
    return "unknown" if remote_checksum.nil?

    current?(remote_checksum) ? "ok" : "needs sync"
  end

  # Whether the last import succeeded and read the repomd.xml with this checksum.
  def current?(remote_checksum) = status == "ok" && repomd_checksum == remote_checksum

  def unlock!
    self.class.where(id: id).update_all("$unset" => { locked_at: true })
  end

  # Removes the builds of this repository from the packages with the given
  # name keys, or from all packages, and deletes the packages that have no
  # builds left. Returns the number of changed and of deleted packages.
  def remove_builds(name_keys: nil)
    return [ 0, 0 ] if name_keys&.empty?

    named = { "name_key" => { "$in" => name_keys } } if name_keys
    changed = Package.collection.update_many(named || { "builds.repo" => key }, { "$pull" => { "builds" => { "repo" => key } } }).modified_count
    deleted = Package.collection.delete_many({ **named, "builds" => { "$size" => 0 } }).deleted_count
    [ changed, deleted ]
  end
end

# Imports the packages of one repository into the catalog.
#
# The import reads the whole primary.xml and appdata.xml before it writes the
# packages, so a failed download or a broken file leaves them as they were. It keeps every build (version and architecture) of each package,
# in memory. A repository such as
# Leap 16.0 oss keeps its old updates, so it has many versions of one package.
#
# Each build stores a digest of the repository's data for its package. The
# import writes only the packages whose digest changed, because a new
# Tumbleweed snapshot changes only a part of its packages.
#
# The other metadata files of the repository add AppStream data (appdata.xml
# with its icons) to the packages, changelogs
# (other.xml) to the Changelog collection, and advisories (updateinfo.xml) to
# the Advisory collection. The import downloads each file completely and makes
# sure that its checksum matches before it reads the file.
# ponytail: whole repository in memory, see the README for the measured peak. Write in batches if a repository outgrows the worker.
class RepositoryImport
  BATCH_SIZE = 1_000
  # Seconds between two progress messages.
  PROGRESS_INTERVAL = 2
  # The package fields that come from the repository with the highest priority.
  METADATA = %i[name summary description license url group app].freeze
  # The build fields from primary.xml that the catalog stores.
  BUILD_FIELDS = %i[name arch epoch version release build_time location checksum checksum_type source_rpm vendor
    package_size installed_size files].freeze

  include ActiveSupport::NumberHelper

  # After an import: { downloaded: bytes, packages_added:, packages_removed:, builds_added:, builds_removed: }.
  # nil when the repository was unchanged, locked or failed.
  attr_reader :repository, :stats

  def initialize(repository, force: false, logger: Rails.logger)
    @repository = repository
    @force = force
    @logger = logger
  end

  # Returns :imported, :unchanged or :locked.
  def call
    @started = monotonic
    unless repository.lock!
      log "skipped: another import holds the lock"
      return :locked
    end

    begin
      # Another import can finish between loading this record and taking the lock.
      repository.reload
      repomd = Repodata.repomd(repository.base_url)
      if unchanged?(repomd)
        log "unchanged since the import at #{repository.imported_at&.utc&.iso8601}, skipped"
        return :unchanged
      end

      import(repomd)
      :imported
    rescue StandardError => e
      log "failed after #{seconds(@started)}: #{e.class}: #{e.message}", level: :error
      repository.set(status: "failed", error: "#{e.class}: #{e.message}")
      raise
    ensure
      repository.unlock!
    end
  end

  private

  def unchanged?(repomd)
    !@force && repository.current?(repomd.checksum)
  end

  def import(repomd)
    @downloaded = repomd.primary.size
    signing_key = Repodata.signing_key(repository.base_url)
    packages = read_builds(repomd)
    @published_at = repomd.published_at || Time.current
    add_package_data(repomd, packages)
    existing = existing_builds

    written = write(packages, existing)
    dropped = existing.keys - packages.keys
    changed, deleted = repository.remove_builds(name_keys: dropped)
    sync_changelogs(repomd, packages)
    sync_advisories(repomd)
    @stats = {
      downloaded: @downloaded,
      packages_added: (packages.keys - existing.keys).size, packages_removed: dropped.size,
      builds_added: packages.sum { |key, entry| (entry[:builds].keys - existing.dig(key, :builds).to_a).size },
      builds_removed: existing.sum { |key, old| (old[:builds] - packages.dig(key, :builds)&.keys.to_a).size }
    }

    repository.update!(
      repomd_checksum: repomd.checksum, published_at: repomd.published_at,
      status: "ok", error: nil,
      package_count: packages.size, imported_at: Time.current,
      arches: packages.values.flat_map { |entry| entry[:builds].values.map { it[:arch] } }.uniq.sort,
      release_builds: @release_builds.values, signing_key:
    )
    repository.distribution&.detect_end_of_life!
    log "synced in #{seconds(@started)}: wrote #{delimited(written)}, removed #{delimited(changed)} dropped packages, " \
      "deleted #{delimited(deleted)} without builds, #{memory}"
  end

  # { name_key => { digest:, builds: [ [ name, arch, epoch, version, release ] ], version_changed_at: } }
  # of the packages that this repository has in the catalog.
  def existing_builds
    own = { "$filter" => { input: "$builds", cond: { "$eq" => [ "$$this.repo", repository.key ] } } }
    fields = %w[name arch epoch version release digest].map { "$$this.#{it}" }
    Package.collection.aggregate([
      { "$match" => { "builds.repo" => repository.key } },
      { "$project" => { _id: 0, name_key: 1, builds: { "$map" => { input: own, in: fields } },
        version_changed_at: { "$max" => { "$map" => { input: own, in: "$$this.version_changed_at" } } } } }
    ]).to_h do
      [ it["name_key"], { digest: it["builds"].first&.last, builds: it["builds"].map { |build| build.first(5) },
        version_changed_at: it["version_changed_at"] } ]
    end
  end

  # When the newest version of the package last went up in this repository:
  # the publish time of this repository data for a version update, else the
  # time of the old builds. A rebuild (only a new release) keeps the time. A
  # new package, and so the first import of a repository, has none.
  def version_changed_at(entry, old)
    return unless old

    newest = ->(keys) { keys.map { |key| [ key[2], key[3], nil ] }.max { |a, b| RpmVersion.compare_evr(a, b) } }
    RpmVersion.compare_evr(newest.(entry[:builds].keys), newest.(old[:builds])).positive? ? @published_at : old[:version_changed_at]
  end

  # Returns the number of packages that it wrote.
  def write(packages, existing)
    changed = packages.filter_map do |key, entry|
      digest = digest(entry)
      [ key, entry, digest ] unless existing.dig(key, :digest) == digest
    end
    builds = packages.sum { |_, entry| entry[:builds].size }
    log "parsed #{delimited(packages.size)} packages with #{delimited(builds)} builds in #{seconds(@started)}, " \
      "#{delimited(changed.size)} new or changed"

    written = 0
    changed.each_slice(BATCH_SIZE) do |batch|
      Package.collection.bulk_write(batch.map { |key, entry, digest| upsert(key, entry, digest, version_changed_at(entry, existing[key])) }, ordered: false)
      written += batch.size
      progress { "wrote #{delimited(written)} of #{delimited(changed.size)} packages (#{percent(written, changed.size)})" }
    end
    written
  end

  # Changes when the package data or the repository settings that the
  # import writes into the package change.
  def digest(entry)
    data = [
      repository.distro, repository.tier, repository.priority,
      entry[:metadata].slice(*METADATA),
      entry[:builds].sort.map(&:last)
    ]
    Digest::SHA256.hexdigest(JSON.generate(data))[0, 32]
  end

  # Downloads primary.xml and parses it while the download runs. Returns
  # { name_key => { metadata: newest package hash, builds: { [name, arch, epoch, version, release] => build fields } } }
  # Names that differ only in case (texlive-IEEEtran, texlive-ieeetran) share
  # one entry. Each build keeps its exact RPM name. If the file lists the same
  # build twice, the one with the newer build time stays.
  def read_builds(repomd)
    size = repomd.primary.size
    packages = {}
    @release_builds = {}
    parsed = downloaded = 0
    # The first progress message comes after PROGRESS_INTERVAL, so a small repository has none.
    @last_progress = monotonic
    log "downloading #{file_name(repomd.primary.href)} (#{human_size(size)}) from #{repository.base_url}"
    Repodata.each_remote_package(repository.base_url, repomd.primary, progress: ->(bytes) { downloaded = bytes }) do |pkg|
      parsed += 1
      progress do
        "downloaded #{human_size(downloaded)} of #{human_size(size)} (#{percent(downloaded, size)}), " \
          "parsed #{delimited(parsed)} packages, #{memory}"
      end
      entry = packages[Package.key_for(pkg[:name])] ||= { metadata: pkg, builds: {} }
      build_key = pkg.values_at(:name, :arch, :epoch, :version, :release)
      current = entry[:builds][build_key]
      if current.nil? || pkg[:build_time] >= current[:build_time]
        entry[:builds][build_key] = pkg.slice(*BUILD_FIELDS)
      end
      entry[:metadata] = pkg if pkg[:build_time] >= entry[:metadata][:build_time]
      keep_release_build(pkg) if pkg[:end_of_life]
    end
    packages
  end

  # Adds the AppStream data of appdata.xml, with its icon, to the metadata of
  # each package. A repository without appdata.xml, such as an update
  # repository, adds no key, so its packages keep the values of the other
  # repositories. See #upsert.
  def add_package_data(repomd, packages)
    apps = fetch(repomd, "appdata") { Repodata.apps(it) }
    icons = (fetch(repomd, "appdata-icons") { Repodata.icons(it) } if apps&.any?) || {}
    packages.each_value do |entry|
      metadata = entry[:metadata]
      metadata[:app] = apps[metadata[:name]]&.then { |app| app.merge("icon" => icons[app["icon"]]).compact } if apps
    end
  end

  # Stores the changelog of each source RPM of the builds, from other.xml.
  # All binary packages of a source RPM share its changelog, so the import
  # stores it once per repository. It writes only the changelogs of new
  # source RPMs, and deletes those that no build comes from any more.
  # ponytail: builds without a source RPM, as in some third-party repositories, get no changelog. Key those by pkgid if they matter.
  def sync_changelogs(repomd, packages)
    # { pkgid => source RPM }
    sources = packages.values.flat_map { it[:builds].values }.filter_map { [ it[:checksum], it[:source_rpm] ] if it[:checksum] && it[:source_rpm] }.to_h
    existing = Changelog.where(repo: repository.key).pluck(:source_rpm).to_set
    missing = sources.values.to_set - existing
    if missing.any?
      fetch(repomd, "other") do |io|
        Repodata.each_changelog(io, only: ->(pkgid) { missing.include?(sources[pkgid]) }).lazy
          .filter_map { |pkgid, entries| { repo: repository.key, source_rpm: sources[pkgid], entries: } if missing.delete?(sources[pkgid]) }
          .each_slice(BATCH_SIZE) { Changelog.collection.insert_many(it, ordered: false) }
      end
    end
    dropped = existing - sources.values
    Changelog.where(repo: repository.key, :source_rpm.in => dropped.to_a).delete_all if dropped.any?
  end

  # Replaces the advisories of the repository with those of its updateinfo.xml.
  def sync_advisories(repomd)
    advisories = fetch(repomd, "updateinfo") { Repodata.advisories(it) } || []
    advisories.each_slice(BATCH_SIZE) do |batch|
      Advisory.collection.bulk_write(batch.map do |advisory|
        filter = { repo: repository.key, advisory_id: advisory["advisory_id"] }
        { replace_one: { filter:, replacement: advisory.merge(filter), upsert: true } }
      end, ordered: false)
    end
    Advisory.where(repo: repository.key, :advisory_id.nin => advisories.pluck("advisory_id")).delete_all
  end

  # Downloads the metadata file of this type and yields it. Returns the
  # result of the block, or nil if the repository has no such file.
  def fetch(repomd, type)
    file = repomd.files[type] or return
    log "downloading #{file_name(file.href)} (#{human_size(file.size)})"
    @downloaded += file.size
    Repodata.download(repository.base_url, file) { yield it }
  end

  # The name of a metadata file without the checksum in front of it.
  def file_name(href) = File.basename(href).sub(/\A\h+-/, "")

  # Keeps the build that rpm ranks highest of each release package, with the
  # end of support that it declares. See Distribution#detect_end_of_life!.
  def keep_release_build(pkg)
    build = pkg.slice(:name, :epoch, :version, :release, :end_of_life).stringify_keys
    current = @release_builds[build["name"]]
    @release_builds[build["name"]] = build if current.nil? || RpmVersion.compare_evr(Repository.evr(build), Repository.evr(current)).positive?
  end

  # Replaces this repository's builds of one package in a single atomic
  # update. The values go through $literal, because a value that starts
  # with "$" would otherwise be read as a field path.
  def upsert(key, entry, digest, version_changed_at)
    builds = entry[:builds].values.map { build_document(it, digest, version_changed_at) }
    take_metadata = { "$gte" => [ repository.priority, { "$ifNull" => [ "$metadata_priority", -Float::INFINITY ] } ] }
    # A field that the repository does not publish keeps its value.
    metadata = METADATA.select { entry[:metadata].key?(it) }.to_h do |field|
      [ field, { "$cond" => [ take_metadata, { "$literal" => entry[:metadata][field] }, "$#{field}" ] } ]
    end

    {
      update_one: {
        filter: { name_key: key },
        update: [ {
          "$set" => metadata.merge(
            name_tokens: { "$literal" => Package.tokens_for(key) },
            metadata_priority: { "$cond" => [ take_metadata, repository.priority, "$metadata_priority" ] },
            builds: { "$concatArrays" => [
              { "$filter" => { input: { "$ifNull" => [ "$builds", [] ] }, cond: { "$ne" => [ "$$this.repo", repository.key ] } } },
              { "$literal" => builds }
            ] },
            created_at: { "$ifNull" => [ "$created_at", "$$NOW" ] },
            updated_at: "$$NOW"
          )
        } ],
        upsert: true
      }
    }
  end

  def log(message, level: :info)
    @logger.public_send(level, "#{repository.key}: #{message}")
  end

  # Logs the message at most every PROGRESS_INTERVAL seconds.
  def progress
    return if @last_progress && monotonic - @last_progress < PROGRESS_INTERVAL

    @last_progress = monotonic
    log yield
  end

  # Peak resident memory of this process, where /proc exists (Linux).
  def memory
    "memory #{File.read("/proc/self/status")[/VmHWM:\s+(\d+)/, 1].to_i / 1024} MB"
  rescue SystemCallError
    "memory unknown"
  end

  def monotonic = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  def seconds(since) = "#{(monotonic - since).round(1)}s"
  def delimited(number) = number_to_delimited(number)
  def human_size(bytes) = number_to_human_size(bytes)
  def percent(part, total) = total.to_i.positive? ? "#{(100.0 * part / total).floor}%" : "?%"

  def build_document(pkg, digest, version_changed_at)
    pkg.slice(*BUILD_FIELDS).stringify_keys.merge(
      "_id" => BSON::ObjectId.new, "repo" => repository.key, "distro" => repository.distro, "tier" => repository.tier,
      "build_time" => Time.at(pkg[:build_time]).utc, "digest" => digest, "version_changed_at" => version_changed_at
    ).compact
  end
end

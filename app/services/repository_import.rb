# Imports the packages of one repository into the catalog.
#
# The import reads the whole primary.xml before it writes anything, so a failed
# download or a broken file leaves the catalog as it was. It keeps every build
# (version and architecture) of each package, in memory. A repository such as
# Leap 16.0 oss keeps its old updates, so it has many versions of one package.
#
# Each build stores a digest of the repository's data for its package. The
# import writes only the packages whose digest changed, because a new
# Tumbleweed snapshot changes only a part of its packages.
# ponytail: whole repository in memory, see the README for the measured peak. Write in batches if a repository outgrows the worker.
class RepositoryImport
  BATCH_SIZE = 1_000
  # Seconds between two progress messages.
  PROGRESS_INTERVAL = 2

  include ActiveSupport::NumberHelper

  attr_reader :repository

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
      log "checking #{repository.base_url}/repodata/repomd.xml"
      repomd = Repodata.repomd(repository.base_url)
      if unchanged?(repomd)
        log "unchanged since the import at #{repository.imported_at&.utc&.iso8601}, skipped"
        return :unchanged
      end

      import(repomd)
      log "synced in #{seconds(@started)}, #{memory}"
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
    !@force && repository.status == "ok" && repository.repomd_checksum == repomd.checksum
  end

  def import(repomd)
    packages = read_builds(repomd)
    existing = existing_digests

    write(packages, existing)
    changed, deleted = repository.remove_builds(name_keys: existing.keys - packages.keys)
    log "removed #{delimited(changed)} dropped packages, deleted #{delimited(deleted)} without builds"

    repository.update!(
      repomd_checksum: repomd.checksum, published_at: repomd.published_at,
      status: "ok", error: nil,
      package_count: packages.size, imported_at: Time.current,
      arches: packages.values.flat_map { |entry| entry[:builds].values.map { it[:arch] } }.uniq.sort,
      release_builds: @release_builds.values
    )
    repository.distribution&.detect_end_of_life!
  end

  # { name_key => digest } of the packages that this repository has in the catalog.
  def existing_digests
    Package.collection.find({ "builds.repo" => repository.key })
      .projection(name_key: 1, builds: { "$elemMatch" => { repo: repository.key } })
      .to_h { [ it["name_key"], it["builds"]&.first&.[]("digest") ] }
  end

  def write(packages, existing)
    started = monotonic
    changed = packages.filter_map do |key, entry|
      digest = digest(entry)
      [ key, entry, digest ] unless existing[key] == digest
    end
    log "#{delimited(changed.size)} of #{delimited(packages.size)} packages are new or changed"

    written = 0
    changed.each_slice(BATCH_SIZE) do |batch|
      Package.collection.bulk_write(batch.map { |key, entry, digest| upsert(key, entry, digest) }, ordered: false)
      written += batch.size
      progress { "wrote #{delimited(written)} of #{delimited(changed.size)} packages (#{percent(written, changed.size)})" }
    end
    log "wrote #{delimited(written)} packages in #{seconds(started)}"
  end

  # Changes when the package data or the repository settings that the
  # import writes into the package change.
  def digest(entry)
    data = [
      repository.distro, repository.tier, repository.priority,
      entry[:metadata].slice(:name, :summary, :description, :license, :url),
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
    started = monotonic
    size = repomd.primary_size
    packages = {}
    @release_builds = {}
    parsed = downloaded = 0
    log "downloading and parsing #{repomd.primary_href.split("-").last} (#{human_size(size)})"
    Repodata.each_remote_package(
      "#{repository.base_url}/#{repomd.primary_href}",
      checksum_type: repomd.primary_checksum_type, checksum: repomd.primary_checksum,
      progress: ->(bytes) { downloaded = bytes }
    ) do |pkg|
      parsed += 1
      progress do
        "downloaded #{human_size(downloaded)} of #{human_size(size)} (#{percent(downloaded, size)}), " \
          "parsed #{delimited(parsed)} packages, #{memory}"
      end
      entry = packages[Package.key_for(pkg[:name])] ||= { metadata: pkg, builds: {} }
      build_key = pkg.values_at(:name, :arch, :epoch, :version, :release)
      current = entry[:builds][build_key]
      if current.nil? || pkg[:build_time] >= current[:build_time]
        entry[:builds][build_key] = pkg.slice(:name, :arch, :epoch, :version, :release, :build_time, :location)
      end
      entry[:metadata] = pkg if pkg[:build_time] >= entry[:metadata][:build_time]
      keep_release_build(pkg) if pkg[:end_of_life]
    end
    builds = packages.sum { |_, entry| entry[:builds].size }
    log "downloaded #{human_size(downloaded)} and parsed #{delimited(parsed)} packages in #{seconds(started)}, checksum ok: " \
      "#{delimited(packages.size)} names, #{delimited(builds)} builds, #{memory}"
    packages
  end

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
  def upsert(key, entry, digest)
    builds = entry[:builds].values.map { build_document(it, digest) }
    take_metadata = { "$gte" => [ repository.priority, { "$ifNull" => [ "$metadata_priority", -Float::INFINITY ] } ] }
    metadata = %i[name summary description license url].to_h do |field|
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

  # Current and peak resident memory of this process, where /proc exists (Linux).
  def memory
    status = File.read("/proc/self/status")
    rss, peak = status[/VmRSS:\s+(\d+)/, 1], status[/VmHWM:\s+(\d+)/, 1]
    "memory #{rss.to_i / 1024} MB (peak #{peak.to_i / 1024} MB)"
  rescue SystemCallError
    "memory unknown"
  end

  def monotonic = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  def seconds(since) = "#{(monotonic - since).round(1)}s"
  def delimited(number) = number_to_delimited(number)
  def human_size(bytes) = number_to_human_size(bytes)
  def percent(part, total) = total.to_i.positive? ? "#{(100.0 * part / total).floor}%" : "?%"

  def build_document(pkg, digest)
    {
      "_id" => BSON::ObjectId.new, "name" => pkg[:name], "repo" => repository.key, "distro" => repository.distro,
      "arch" => pkg[:arch], "epoch" => pkg[:epoch], "version" => pkg[:version], "release" => pkg[:release],
      "tier" => repository.tier, "build_time" => Time.at(pkg[:build_time]).utc,
      "location" => pkg[:location], "digest" => digest
    }
  end
end

namespace :catalog do
  no_repositories = "No repositories in the database. Run bin/rails db:seed to add the repositories from config/repositories.yml."

  desc "Import repositories now, without Sidekiq: all, or the keys given, as in catalog:sync[tumbleweed-oss,leap-16.0-oss]. " \
    "FORCE=1 imports unchanged repositories too."
  task :sync, [ :key ] => :environment do |_task, args|
    $stdout.sync = true
    logger = ActiveSupport::Logger.new($stdout)
    logger.formatter = proc { |_severity, time, _progname, message| "#{time.strftime("%H:%M:%S")} #{message}\n" }
    keys = [ args[:key], *args.extras ].compact_blank
    repositories = Repository.order_by(key: 1).to_a
    abort no_repositories if repositories.empty?
    unknown = keys - repositories.map(&:key)
    abort "Unknown repository: #{unknown.join(", ")}. Valid keys: #{repositories.map(&:key).join(", ")}" if unknown.any?
    repositories = repositories.select { keys.include?(it.key) } if keys.any?
    logger.info "syncing #{repositories.size} #{"repository".pluralize(repositories.size)}"

    started = Time.current
    results = repositories.to_h do |repository|
      [ repository.key, RepositoryImport.new(repository, force: ENV["FORCE"].present?, logger:).call ]
    rescue StandardError
      [ repository.key, :failed ]
    end
    summary = results.values.tally.map { |result, count| "#{count} #{result}" }.join(", ")
    logger.info "done in #{(Time.current - started).round(1)}s: #{summary}"
    exit 1 if results.value?(:failed)
  end

  desc "Show the import status of each repository, and which repositories changed since their import"
  task status: :environment do
    # STATUS: ok, needs sync (the repository published new metadata), new, failed with the error,
    # syncing, or unknown (repomd.xml could not be read). It is the last column, because an error is long.
    # UPDATED AT: when openSUSE published the repository. SYNCED AT: when the catalog last synced it.
    repositories = Repository.order_by(key: 1).to_a
    abort no_repositories if repositories.empty?
    format = "%-26s %9s  %-20s  %-20s  %s\n"
    printf format, "REPOSITORY", "PACKAGES", "UPDATED AT", "SYNCED AT", "STATUS"
    repomds = Repository.published_repomds(repositories)
    Repository.by_distribution(repositories).each do |distribution, group|
      support = distribution.supported_until&.then { distribution.end_of_life? ? "(end of life since #{it.iso8601})" : "(supported until #{it.iso8601})" }
      puts "", [ distribution.name, support ].compact.join(" ")
      group.each do |r|
        status = r.sync_status(repomds[r.key]&.checksum)
        status = "failed: #{r.error}" if status == "failed"
        printf format, "  #{r.key}", r.package_count, r.latest_published_at(repomds[r.key])&.utc&.iso8601, r.imported_at&.utc&.iso8601, status
      end
    end
  end
end

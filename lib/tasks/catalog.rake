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
    imports = repositories.map { RepositoryImport.new(it, force: ENV["FORCE"].present?, logger:) }
    results = imports.map do |import|
      import.call
    rescue StandardError
      :failed
    end
    summary = results.tally.map { |result, count| "#{count} #{result}" }.join(", ")
    logger.info "done in #{(Time.current - started).round(1)}s: #{summary}"

    # The result and the counts of each repository, then their totals. Only an
    # import has counts: an unchanged repository downloads nothing.
    # Each import updates its repository in memory, package_count included.
    columns = %i[downloaded packages_added packages_removed builds_added builds_removed]
    cells = ->(stats) { stats ? [ ActiveSupport::NumberHelper.number_to_human_size(stats[:downloaded]), *stats.values_at(*columns.drop(1)) ] : [ "" ] * 5 }
    totals = columns.to_h { |column| [ column, imports.sum { it.stats&.fetch(column).to_i } ] }
    rows = repositories.zip(results, imports).map { |repository, result, import| [ repository.key, result, repository.package_count, *cells[import.stats] ] }
    format = "%-#{[ "REPOSITORY", *repositories.map(&:key) ].map(&:length).max}s  %-10s %9s %10s %10s %10s %10s %10s\n"
    puts
    printf format, "REPOSITORY", "RESULT", "PACKAGES", "DOWNLOAD", "+PACKAGES", "-PACKAGES", "+BUILDS", "-BUILDS"
    rows.each { printf format, *it }
    printf format, "total", "", repositories.sum { it.package_count.to_i }, *cells[totals]
    count = Package.count
    puts "", "#{count} #{"package".pluralize(count)} in the catalog"
    exit 1 if results.include?(:failed)
  end

  desc "Show the import status of each repository, and which repositories changed since their import"
  task status: :environment do
    # STATUS: ok, needs sync (the repository published new metadata), new, failed with the error,
    # syncing, or unknown (repomd.xml could not be read). It is the last column, because an error is long.
    # UPDATED AT: when openSUSE published the repository. SYNCED AT: when the catalog last synced it.
    repositories = Repository.order_by(key: 1).to_a
    abort no_repositories if repositories.empty?
    # The first column is as wide as the longest key, with its indent of 2 spaces.
    width = [ "REPOSITORY".length, *repositories.map { it.key.length + 2 } ].max
    format = "%-#{width}s %9s  %-20s  %-20s  %s\n"
    printf format, "REPOSITORY", "PACKAGES", "UPDATED AT", "SYNCED AT", "STATUS"
    repomds = Repository.published_repomds(repositories)
    Repository.by_distribution(repositories).each do |distribution, group|
      puts "", [ distribution.name, distribution.support_label&.then { "(#{it})" } ].compact.join(" ")
      group.each do |r|
        status = r.sync_status(repomds[r.key]&.checksum)
        status = "failed: #{r.error}" if status == "failed"
        printf format, "  #{r.key}", r.package_count, r.latest_published_at(repomds[r.key])&.utc&.iso8601, r.imported_at&.utc&.iso8601, status
      end
    end
  end
end

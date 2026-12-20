# The totals of the catalog, as bin/rails catalog:status shows them. The page
# loads the list of repositories in a lazy Turbo Frame, as the distributions
# page does.
class StatsController < ApplicationController
  def show
    @package_count = Package.estimated_count
    @advisory_count = Advisory.estimated_count
    @distribution_count = Distribution.where(:key.ne => Distribution::ANY).count
    repositories = Repository.only(:status, :package_count, :imported_at, :locked_at).to_a
    @repository_count = repositories.size
    @statuses = repositories.map(&:stored_status).tally.sort
    @build_count = repositories.sum { it.package_count.to_i }
    @synced_at = repositories.filter_map(&:imported_at).max
    # Bytes on disk of the data and the indexes, compressed.
    @database_size = Mongoid.default_client.database.command(dbStats: 1).first["totalSize"]
    # The jobs of config/schedule.yml, as the Sidekiq process stored them in Redis.
    @cron_jobs = Sidekiq::Cron::Job.all.sort_by(&:name)
  end
end

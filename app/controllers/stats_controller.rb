# The totals of the catalog, as bin/rails catalog:status shows them. The page
# loads the list of repositories in a lazy Turbo Frame, as the distributions
# page does, because its status check reads the repomd.xml of every repository.
class StatsController < ApplicationController
  def show
    @package_count = Package.estimated_count
    @advisory_count = Advisory.estimated_count
    @distribution_count = Distribution.count
    repositories = Repository.only(:status, :package_count, :imported_at, :locked_at).to_a
    @repository_count = repositories.size
    # The stored status of each repository, without the check of repomd.xml.
    @statuses = repositories.map { it.locked? ? "syncing" : it.status }.tally.sort
    @build_count = repositories.sum { it.package_count.to_i }
    @synced_at = repositories.filter_map(&:imported_at).max
    # Bytes on disk of the data and the indexes, compressed.
    @database_size = Mongoid.default_client.database.command(dbStats: 1).first["totalSize"]
  end
end

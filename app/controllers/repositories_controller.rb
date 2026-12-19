class RepositoriesController < ApplicationController
  PER_PAGE = 100
  # How long the status check caches the repomd.xml checksum of a repository.
  CHECKSUM_TTL = 5.minutes

  # The home page and the distribution page load this table in a lazy Turbo
  # Frame, because the status check reads the repomd.xml of every repository.
  # With distro, shows only the repositories of that distribution, and the
  # "any" repositories that serve every distribution.
  def index
    @repositories = Repository.order_by(key: 1)
    @repositories = @repositories.where(:distro.in => [ params[:distro], Distribution::ANY ]) if params[:distro].present?
    @repositories = @repositories.to_a
    @groups = Repository.by_distribution(@repositories)
    @repomds = Repository.published_repomds(@repositories, expires_in: CHECKSUM_TTL)
  end

  def show
    @repository = Repository.find_by(key: params[:key])
    @repomd = Repository.published_repomds([ @repository ], expires_in: CHECKSUM_TTL)[@repository.key]
    @status = @repository.sync_status(@repomd&.checksum)
    @page = [ params[:page].to_i, 1 ].max
    @filter = params[:q].to_s.strip.first(PackageSearch::MAX_QUERY_LENGTH)
    packages = Package.where("builds.repo" => @repository.key)
    packages = packages.where(name_key: /#{Regexp.escape(Package.key_for(@filter))}/) if @filter.present?
    # Without a filter, the count that the last import stored, if there is one.
    @total = (@repository.package_count if @filter.blank?) || packages.count
    # The package links select this distribution and an architecture of this repository.
    @arch = preferred_arch(@repository.arches - %w[noarch])
    @packages = packages.order_by(name_key: 1).only(:name, :summary).skip((@page - 1) * PER_PAGE).limit(PER_PAGE).to_a
  end
end

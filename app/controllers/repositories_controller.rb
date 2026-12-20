class RepositoriesController < ApplicationController
  PER_PAGE = 100

  # With distro, shows only the repositories of that distribution, and the
  # "any" repositories that serve every distribution.
  def index
    @repositories = Repository.order_by(key: 1)
    @repositories = @repositories.where(:distro.in => [ params[:distro], Distribution::ANY ]) if params[:distro].present?
    @repositories = @repositories.to_a
    @groups = Repository.by_distribution(@repositories)
  end

  def show
    @repository = Repository.find_by(key: params[:key])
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

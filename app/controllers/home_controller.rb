class HomeController < ApplicationController
  # The architectures that the search form offers. Other RPM architectures, such as
  # i586 in the Tumbleweed repository, are extra builds and noarch matches all.
  ARCHES = %w[aarch64 ppc64le s390x x86_64].freeze
  # How many results a page of the search shows. The API keeps the default of PackageSearch.
  RESULTS_PER_PAGE = 50
  # How many advisories, and how many version updates, the landing page lists.
  LATEST_UPDATES = 15
  # The landing page lists the new versions of these distributions, and the advisories of the others.
  VERSION_UPDATE_DISTROS = [ "tumbleweed", Distribution::ANY ].freeze
  # The landing page and the feed skip the new versions of these repositories,
  # which would fill the list. The feed of one of their packages has them.
  SKIPPED_UPDATE_REPOS = %w[microsoft-edge].freeze

  def show
    @distributions = Distribution.ordered.to_a
    # The search form filters by a distribution, or nil for all distributions, and
    # by an architecture: the selection, else the remembered one, else a default.
    # "any openSUSE" is no distribution, so only the detail pane offers it.
    @search_distros = @distributions.reject(&:shared?)
    @distro = remembered(:distro).presence_in(@search_distros.map(&:key))
    @arch = preferred_arch(ARCHES, remembered(:arch))
    remember_search if params.key?(:q)
    @query = PackageSearch.clean(params[:q])
    # Without a search term, the page is a landing page with the latest updates.
    return latest_updates if @query.empty?

    # The words that the result list and the detail pane mark.
    @words = @query.split
    # A click in the result list loads only the detail pane, so the search does not run again.
    if turbo_frame_request_id == "package"
      @package = Package.named(params[:pkg])
      choose_builds
      return render partial: "package"
    end

    # The result list needs no builds. Only the selected package loads them.
    @result = PackageSearch.new(@query, distro: @distro, arch: @arch, page: params[:page], per_page: RESULTS_PER_PAGE,
      fields: %i[name name_key summary]).call
    # The detail pane shows the selected package, else the first result.
    names = @result.packages.map(&:name)
    return if names.empty?

    @package = Package.named(params[:pkg].presence_in(names) || names.first)
    choose_builds
  end

  # The updates of the landing page as an Atom feed. distro limits them to a
  # distribution, as the updates selection does, and pkg to a package.
  def feed
    @distributions = Distribution.ordered.to_a
    @distro = params[:distro].presence_in(@distributions.reject(&:shared?).map(&:key))
    @package = Package.where(name_key: Package.key_for(params[:pkg])).only(:name, :name_key).first! if params[:pkg].present?
    load_updates(@distro, @package, description: true)
    @version_changelogs = Changelog.by_source(@version_updates.map(&:repo), @version_updates.filter_map(&:source_rpm))
  end

  def opensearch
    render content_type: "application/opensearchdescription+xml"
  end

  private

  # The landing page: the updates of the distribution in the updates selection, which a cookie remembers.
  def latest_updates
    @update_choices = @distributions.reject(&:shared?)
    @update_distro = remembered(:updates).presence_in(@update_choices.map(&:key))
    load_updates(@update_distro)
    # The page loads the advisory text and the changelog entries when their toggles open.
    @update_changelogs = Advisory.changelogs(@updates)
    @version_changelogs = Changelog.by_source(@version_updates.map(&:repo), @version_updates.filter_map(&:source_rpm), only: %i[repo source_rpm])
  end

  # The newest advisories and the newest version updates, and both in one list,
  # newest first (@entries), with the distribution of each repository:
  # { repo => Distribution }. With a distribution, only those of that distribution. With a package, only those of that package.
  # Tumbleweed also shows the third-party repositories for every distribution.
  # Only with description do the advisories hold their text.
  def load_updates(update_distro, package = nil, description: false)
    selected = update_distro ? [ update_distro ] : @distributions.map(&:key)
    distributions = @distributions.index_by(&:key)
    repos = Repository.pluck(:key, :distro, :tier)
    @update_distributions = repos.to_h { |key, distro, _| [ key, distributions[distro] ] }

    advisory_distros = selected - VERSION_UPDATE_DISTROS
    @updates = Advisory.latest(LATEST_UPDATES, repos.filter_map { |key, distro, _| key if advisory_distros.include?(distro) }, name: package&.name, description:)

    # The devel projects change too often.
    version_distros = selected.include?("tumbleweed") ? VERSION_UPDATE_DISTROS : []
    version_repos = repos.filter_map { |key, distro, tier| key if version_distros.include?(distro) && tier != "devel" }
    version_repos -= SKIPPED_UPDATE_REPOS unless package
    @version_updates = Package.version_updates(version_repos, LATEST_UPDATES, name_key: package&.name_key)
    @entries = (@updates + @version_updates).sort_by { -(it.try(:issued_at) || it.version_changed_at).to_i }
  end

  # The builds of the package for the distribution and architecture of the search.
  # For all distributions, the detail pane offers each distribution, and disables
  # those without a build for the architecture. It offers "any openSUSE" only if
  # the package has a build there. It installs on the remembered distribution,
  # else on the first one with a build.
  def choose_builds
    builds = @package.builds.select { it.matches?(nil, @arch) }
    @build_distros = @distributions.map(&:key) & builds.map(&:distro)
    @distro_choices = @distributions.reject { it.shared? && @build_distros.exclude?(it.key) }
    @install_distro = @distro || remembered(:install).presence_in(@build_distros) || @build_distros.first
    @builds = builds.select { it.distro == @install_distro }
  end

  # The header link on the other pages leads back to this search. The session
  # cookie holds at most 4 KB, so each value is cut to 100 characters.
  def remember_search
    session[:search] = request.query_parameters.slice("q", "page", "pkg").transform_values { it.to_s.first(100) }
  end

  # The selection in the request, which a cookie then remembers. Without one,
  # the remembered selection.
  def remembered(name)
    return cookies[name] unless params.key?(name)

    cookies.permanent[name] = params[name].to_s
  end
end

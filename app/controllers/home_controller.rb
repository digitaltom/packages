class HomeController < ApplicationController
  # The architectures that the detail pane offers. Other RPM architectures, such as
  # i586 in the Tumbleweed repository, are extra builds and noarch matches all.
  ARCHES = %w[aarch64 ppc64le s390x x86_64].freeze

  def show
    @distributions = Distribution.ordered.to_a
    # The search covers all distributions and architectures. The install command
    # in the detail pane has one of each: the selection, else the remembered one, else a default.
    distro = remembered(:distro)
    @distro = (@distributions.find { it.key == distro } || @distributions.first)&.key
    @arch = [ remembered(:arch), client_arch, "x86_64" ].find { ARCHES.include?(it) }
    # The first visit lists nothing. A submitted search with an empty field lists all packages.
    return unless params.key?(:q)

    remember_search
    @query = PackageSearch.clean(params[:q])
    # The words that the result list and the detail pane mark.
    @words = @query.split
    # A click in the result list loads only the detail pane, so the search does not run again.
    if turbo_frame_request_id == "package"
      @package = Package.named(params[:pkg])
      choose_builds
      return render partial: "package"
    end

    # The result list needs no builds. Only the selected package loads them.
    @result = PackageSearch.new(@query, page: params[:page], fields: %i[name name_key summary]).call
    # The detail pane shows the selected package, else the first result.
    names = @result.packages.map(&:name)
    return if names.empty?

    @package = Package.named(params[:pkg].presence_in(names) || names.first)
    choose_builds
  end

  private

  # The detail pane offers only the distributions that have builds of the
  # package, and the architectures that its builds there match. If the package
  # has no build for the selection, the first offered option takes its place.
  def choose_builds
    builds = @package.builds
    @build_distros = @distributions.map(&:key) & builds.map(&:distro)
    @distro = @distro.presence_in(@build_distros) || @build_distros.first
    @build_arches = @distro ? ARCHES.select { |arch| builds.any? { it.matches?(@distro, arch) } } : []
    @arch = [ @arch, "x86_64" ].find { @build_arches.include?(it) } || @build_arches.first
    @builds = @arch ? builds.select { it.matches?(@distro, @arch) } : []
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

  # ponytail: Chrome reports "Linux x86_64" on every Linux machine. Read the Sec-CH-UA-Arch client hint if ARM users get the wrong default.
  def client_arch
    request.user_agent.to_s[/\bLinux (\w+)/, 1]
  end
end

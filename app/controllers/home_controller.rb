class HomeController < ApplicationController
  # Architectures in a Linux User-Agent header that openSUSE names differently.
  CLIENT_ARCHES = { "armv7l" => "armv7hl" }.freeze

  def show
    @distributions = Distribution.ordered.to_a
    @arches = Repository.distinct(:arches).sort
    # The search always has one distribution and one architecture: the
    # selection, else the remembered one, else a default.
    distro = remembered(:distro)
    @distribution = @distributions.find { it.key == distro } || @distributions.first
    @distro = @distribution&.key
    @arch = [ remembered(:arch), client_arch, "x86_64" ].find { @arches.include?(it) } || @arches.first
    # The first visit lists nothing. A submitted search with an empty field lists all packages.
    return unless params.key?(:q)

    remember_search
    @query = PackageSearch.clean(params[:q])
    # The words that the result list and the detail pane mark.
    @words = @query.split
    # A click in the result list loads only the detail pane, so the search does not run again.
    if turbo_frame_request_id == "package"
      @package = Package.named(params[:pkg])
      return render partial: "package"
    end

    # The result list needs no builds. Only the selected package loads them.
    @result = PackageSearch.new(@query, distro: @distro, arch: @arch, page: params[:page], fields: %i[name name_key summary]).call
    # The detail pane shows the selected package, else the first result.
    names = @result.packages.map(&:name)
    @package = Package.named(params[:pkg].presence_in(names) || names.first) if names.any?
  end

  private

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
    arch = request.user_agent.to_s[/\bLinux (\w+)/, 1]
    CLIENT_ARCHES.fetch(arch, arch)
  end
end

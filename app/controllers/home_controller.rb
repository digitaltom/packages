class HomeController < ApplicationController
  # Architectures in a Linux User-Agent header that openSUSE names differently.
  CLIENT_ARCHES = { "armv7l" => "armv7hl" }.freeze

  def show
    @distributions = Distribution.ordered.to_a
    repositories = Repository.only(:key, :base_url, :public_url, :arches).to_a
    @repositories = repositories.index_by(&:key)
    @arches = repositories.flat_map(&:arches).uniq.sort
    @distro = remembered(:distro).presence_in(@distributions.map(&:key))
    @arch = remembered(:arch, client_arch).presence_in(@arches)
    search = PackageSearch.new(params[:q], distro: @distro, arch: @arch, page: params[:page])
    @query = search.query
    # A submitted search with an empty field lists all packages. The first visit lists none.
    @result = search.call if params.key?(:q)
  end

  private

  # The selection in the request, which a cookie then remembers. Without one,
  # the remembered selection, else the default. "All" is remembered as "".
  def remembered(name, default = nil)
    return cookies[name] || default unless params.key?(name)

    cookies.permanent[name] = params[name].to_s
  end

  # ponytail: Chrome reports "Linux x86_64" on every Linux machine. Read the Sec-CH-UA-Arch client hint if ARM users get the wrong default.
  def client_arch
    arch = request.user_agent.to_s[/\bLinux (\w+)/, 1]
    CLIENT_ARCHES.fetch(arch, arch)
  end
end

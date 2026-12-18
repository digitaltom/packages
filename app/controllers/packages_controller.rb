class PackagesController < ApplicationController
  def show
    @package = Package.find_by(name_key: Package.key_for(params[:name]))
    @distributions = Distribution.ordered.index_by(&:key)
    order = @distributions.keys
    builds = @package.builds.sort_by { [ order.index(it.distro) || order.size, it.repo ] }
    @repositories = Repository.where(:key.in => builds.map(&:repo).uniq).index_by(&:key)
    @distro = params[:distro].to_s.presence
    @arches = builds.map(&:arch).uniq.sort
    # The search links here with its filters. Its architecture filter also
    # matches noarch, so the package can lack builds of the selected
    # architecture. Then the page shows all architectures.
    @arch = params[:arch].to_s.presence_in(@arches)
    @distros = [ *builds.map(&:distro), @distro ].compact.uniq
    # As in PackageSearch, an architecture also shows the noarch builds.
    builds = builds.select do |build|
      (!@distro || build.distro == @distro) && (!@arch || [ @arch, "noarch" ].include?(build.arch))
    end
    # [ [ distro, [ [ repo, versions ] ] ] ], in the order of the distributions.
    # Each version holds the builds of one epoch, version and release, one per
    # architecture. The newest version, in the order of rpm, comes first.
    @groups = builds.group_by(&:distro).map do |distro, distro_builds|
      [ distro, distro_builds.group_by(&:repo).map { |repo, repo_builds| [ repo, versions(repo_builds) ] } ]
    end
  end

  private

  def versions(builds)
    builds.group_by(&:evr).values.sort { |a, b| RpmVersion.compare_evr(b.first.evr, a.first.evr) }
  end
end
